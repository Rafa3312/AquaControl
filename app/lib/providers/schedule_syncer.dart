import 'dart:async';
import 'device_provider.dart';
import 'schedule_provider.dart';

/// Mantiene las programaciones del teléfono y las del ESP32 iguales.
///
/// Antes solo se enviaban cuando el usuario cambiaba una programación y, si en
/// ese momento la app no estaba conectada, el cambio se perdía en silencio: el
/// ESP32 nunca recibía el riego de las 3:45. Ahora el envío queda pendiente y
/// se reintenta al reconectar y cada [retryDelay] hasta que el ESP32 responde.
class ScheduleSyncer {
  ScheduleSyncer(this._device, this._schedules,
      {this.retryDelay = const Duration(seconds: 15), bool Function()? canSync})
      : _canSync = canSync ?? (() => true);

  /// Falso cuando esta cuenta es invitada: un invitado solo controla el
  /// programador y NO empuja sus programaciones (borraría las del dueño).
  final bool Function() _canSync;

  final DeviceProvider _device;
  final ScheduleProvider _schedules;
  final Duration retryDelay;

  bool _started = false;
  bool _wasConnected = false;
  bool _sending = false;
  int _version = 0;      // sube con cada cambio; el envío compara contra esto
  int _sentVersion = -1;
  Timer? _retry;

  /// Hay cambios que el ESP32 todavía no confirmó.
  bool get pending => _sentVersion != _version;

  void start() {
    if (_started) return;
    _started = true;
    _version = 1; // al abrir la app se empuja el estado actual una vez
    _schedules.addListener(_onSchedules);
    _device.addListener(_onDevice);
    _wasConnected = _device.isConnected;
    sync();
  }

  void dispose() {
    _retry?.cancel();
    if (_started) {
      _schedules.removeListener(_onSchedules);
      _device.removeListener(_onDevice);
    }
  }

  void _onSchedules() {
    if (_schedules.loading) return;
    _version++;
    sync();
  }

  void _onDevice() {
    final connected = _device.isConnected;
    // Al reconectar se reenvía aunque no haya cambios nuevos
    if (connected && !_wasConnected) _version++;
    _wasConnected = connected;
    if (connected) sync();
  }

  /// Envía las programaciones si hay algo pendiente. Devuelve true si el ESP32
  /// quedó al día.
  Future<bool> sync() async {
    if (_sending) return false;
    if (!_canSync()) return true;
    if (_schedules.loading || !_device.isConnected) return !pending;
    if (!pending) return true;

    _sending = true;
    final version = _version;
    var ok = false;
    try {
      ok = await _device.syncSchedules(toPayload());
    } catch (_) {
      ok = false;
    } finally {
      _sending = false;
    }

    if (ok) {
      _sentVersion = version;
      _retry?.cancel();
      // Si cambió algo mientras se enviaba, se vuelve a enviar
      if (pending) return sync();
      return true;
    }
    _retry?.cancel();
    _retry = Timer(retryDelay, sync);
    return false;
  }

  /// Lista que entiende POST /schedules del firmware.
  List<Map<String, dynamic>> toPayload() => [
        for (final s in _schedules.schedules)
          {
            'id': s.id,
            'active': s.isActive,
            'days': daysToBitmask(s.days),
            'startHour': s.startHour,
            'startMinute': s.startMinute,
            'duration': s.durationMinutes,
            'zone': s.zone,
          },
      ];

  /// [0, 2, 4] (Lun, Mié, Vie) → 0b00010101 = 21
  static int daysToBitmask(List<int> days) {
    var mask = 0;
    for (final d in days) {
      mask |= 1 << d;
    }
    return mask;
  }
}
