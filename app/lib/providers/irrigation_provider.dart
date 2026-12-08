import 'dart:async';
import 'package:flutter/material.dart';
import '../models/rain.dart';
import '../models/smart_irrigation.dart';
import '../models/zone.dart';
import '../services/status_cache.dart';
import '../utils/device_clock.dart';
import 'device_provider.dart';

enum IrrigationStatus { idle, active, scheduled, error }

/// Estado del riego de una zona en la app.
class ZoneRuntime {
  final int id;
  IrrigationStatus status = IrrigationStatus.idle;
  bool manualOverride = false;
  bool scheduledRun = false;
  bool fault = false;
  DateTime? startTime;
  String? stopAt;
  MoistureReading? moisture;   // humedad del suelo (Sprint 6)
  SmartRecord? lastSmart;      // última decisión del riego inteligente

  ZoneRuntime(this.id);

  bool get isActive => status == IrrigationStatus.active;

  String get statusLabel {
    if (fault && !isActive) return 'Falla en la válvula';
    switch (status) {
      case IrrigationStatus.active:
        return scheduledRun ? 'Riego Programado' : 'Riego Manual';
      case IrrigationStatus.scheduled:
        return 'Programado';
      case IrrigationStatus.error:
        return 'Error de conexión';
      case IrrigationStatus.idle:
        return 'En reposo';
    }
  }

  /// Hora en que terminará el riego (null si no tiene duración, como el riego
  /// manual que se detiene a mano).
  DateTime? endsAt;

  String get elapsedTime {
    if (startTime == null) return '00:00';
    final d = DateTime.now().difference(startTime!);
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// Lo que falta para que termine ("04:32", o "1:05:00" con más de una hora);
  /// null si el riego no tiene hora de fin.
  String? get remainingTime {
    final end = endsAt;
    if (end == null) return null;
    var d = end.difference(DateTime.now());
    if (d.isNegative) d = Duration.zero;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  /// Avance 0–1 del riego con la hora de fin exacta (null si no se conoce).
  double? get progress {
    final start = startTime;
    final end = endsAt;
    if (start == null || end == null) return null;
    final total = end.difference(start).inMilliseconds;
    if (total <= 0) return null;
    return (DateTime.now().difference(start).inMilliseconds / total).clamp(0.0, 1.0);
  }
}

/// Controla el riego de cada zona. Las propiedades sin zona (isActive,
/// statusLabel, turnOn…) se refieren a la zona seleccionada en el Dashboard.
class IrrigationProvider extends ChangeNotifier {
  DeviceProvider? _device;
  Timer?          _pollTimer;   // Consulta periódica al ESP cada 5s
  final Map<int, Timer> _endChecks = {};  // consulta al cumplirse un riego

  final Map<int, ZoneRuntime> _zones = {
    for (final id in Zones.ids) id: ZoneRuntime(id),
  };
  int    _selectedZone    = 1;
  double _waterUsageToday = 0;
  RainStatus? _rain;  // sensor de lluvia (Sprint 7); null con firmware anterior
  DateTime? _lastClockSync;  // último intento de poner en hora el programador
  final StatusCache _cache = StatusCache();
  DateTime? _lastSeen;        // última vez que el programador respondió
  DateTime? _lastCacheWrite;
  bool _fromCache = false;    // lo que se muestra viene de la caché, no del programador
  DateTime Function() _now = DateTime.now;
  // Tras apagar una zona desde la app, el sondeo ignora por unos segundos que
  // el ESP32 aún la reporte abierta (el comando /off puede tardar en llegar).
  final Map<int, DateTime> _ignoreOpenUntil = {};
  int    _sessionsToday   = 0;

  // ── Zonas ────────────────────────────────────────────────────────────────
  List<ZoneRuntime> get zones => _zones.values.toList();
  RainStatus? get rain => _rain;

  /// Última vez que el programador respondió (o la guardada en caché).
  DateTime? get lastSeen => _lastSeen;

  /// Los datos mostrados vienen de la caché local (sin conexión con el programador).
  bool get showingCache => _fromCache;
  ZoneRuntime zone(int id) => _zones[id]!;
  int  get selectedZone => _selectedZone;
  bool get anyActive    => _zones.values.any((z) => z.isActive);
  int  get activeCount  => _zones.values.where((z) => z.isActive).length;

  void selectZone(int id) {
    if (!Zones.isValid(id) || id == _selectedZone) return;
    _selectedZone = id;
    notifyListeners();
  }

  ZoneRuntime get _sel => _zones[_selectedZone]!;

  // ── Zona seleccionada ────────────────────────────────────────────────────
  IrrigationStatus get status         => _sel.status;
  bool   get manualOverride  => _sel.manualOverride;
  bool   get isActive        => _sel.isActive;
  bool   get isScheduledRun  => _sel.scheduledRun; // para bloquear botones manuales
  bool   get canManualControl => !_sel.scheduledRun;
  DateTime? get startTime    => _sel.startTime;
  String get statusLabel     => _sel.statusLabel;
  String get elapsedTime     => _sel.elapsedTime;

  bool   get deviceOnline    => _device?.isConnected ?? false;
  double get waterUsageToday => _waterUsageToday;
  int    get sessionsToday   => _sessionsToday;

  // ── Inyectar DeviceProvider ─────────────────────────────────────────────
  void setDeviceProvider(DeviceProvider device) {
    _device = device;
    device.addListener(_onDeviceChanged);
    // Arrancar polling periódico al ESP cada 5 segundos
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) => syncStatus());
    notifyListeners();
  }

  bool _wasConnected = false;

  void _onDeviceChanged() {
    final connected = _device?.isConnected == true;
    // Solo al pasar a conectado se sincroniza de inmediato; los demás avisos
    // del programador (por ejemplo, el estado de la válvula) no vuelven a
    // consultarlo.
    if (connected && !_wasConnected) syncStatus();
    _wasConnected = connected;
    notifyListeners();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // SINCRONIZACIÓN CON EL ESP (estado de cada zona)
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> syncStatus() async {
    final espStatus = await _device?.getStatus();
    if (espStatus == null) return;
    _syncClock(espStatus['rtc']);
    _rememberStatus(espStatus);

    var changed = false;
    for (final zs in ZoneStatus.listFromStatus(espStatus)) {
      final z = _zones[zs.id]!;
      final ignoreUntil = _ignoreOpenUntil[zs.id];
      final ignoreOpen = ignoreUntil != null && _now().isBefore(ignoreUntil);
      if (zs.valveOpen && !z.isActive && !ignoreOpen) {
        // El ESP está regando pero la app no lo sabía → actualizar
        z.status         = IrrigationStatus.active;
        z.manualOverride = zs.manual;
        z.scheduledRun   = !zs.manual;
        // Con firmware v3.9+ se sabe desde cuándo riega; antes se contaba
        // desde que la app lo notó (y al reabrirla el contador volvía a 0)
        z.startTime = _startFrom(zs) ?? z.startTime ?? DateTime.now();
        changed = true;
      } else if (!zs.valveOpen && z.isActive) {
        // El ESP terminó de regar esa zona
        _finishSession(z);
        changed = true;
      } else if (zs.valveOpen && z.isActive) {
        // Corrige el contador si se desvió del real (por ejemplo, tras un
        // riego que la app inició con otra hora)
        final real = _startFrom(zs);
        if (real != null && z.startTime != null &&
            real.difference(z.startTime!).abs() > const Duration(seconds: 3)) {
          z.startTime = real;
        }
      }
      if (zs.valveOpen && z.isActive) _syncEnd(z, zs.remainingSeconds);
      _watchEnd(zs);
      if (z.fault != zs.fault || z.stopAt != zs.stopAt) {
        z.fault  = zs.fault;
        z.stopAt = zs.stopAt;
        changed = true;
      }
      final moistureChanged = z.moisture?.percent != zs.moisture?.percent ||
          z.moisture?.valid != zs.moisture?.valid;
      final smartChanged = z.lastSmart?.reason != zs.lastSmart?.reason ||
          z.lastSmart?.at != zs.lastSmart?.at;
      if (moistureChanged || smartChanged) {
        z.moisture  = zs.moisture;
        z.lastSmart = zs.lastSmart;
        changed = true;
      }
    }
    final rain = RainStatus.fromJson(espStatus['rain']);
    if (rain?.raining != _rain?.raining || rain?.valid != _rain?.valid) {
      _rain = rain;
      changed = true;
    } else if (rain != null) {
      _rain = rain;  // solo cambia el valor crudo: no hace falta avisar
    }
    if (changed) notifyListeners();
  }

  /// Hora en que empezó a regar la zona, según los segundos que reporta el
  /// programador (null si no los reporta).
  DateTime? _startFrom(ZoneStatus zs) {
    final elapsed = zs.elapsedSeconds;
    return elapsed == null ? null : _now().subtract(Duration(seconds: elapsed));
  }

  /// Guarda cuánto falta según el programador. Cambios de 2 s o menos (el
  /// redondeo a segundos y la demora de la red) no mueven la cuenta regresiva.
  void _syncEnd(ZoneRuntime z, int? remainingSeconds) {
    if (remainingSeconds == null) {
      z.endsAt = null;
      return;
    }
    final end = _now().add(Duration(seconds: remainingSeconds));
    final current = z.endsAt;
    if (current == null || end.difference(current).abs() > const Duration(seconds: 2)) {
      z.endsAt = end;
    }
  }

  /// Justo después de la hora de fin que reporta el programador, lo consulta de
  /// nuevo sin esperar al siguiente sondeo (y cada segundo hasta que cierre):
  /// así la app no tarda en reflejar que el riego terminó.
  void _watchEnd(ZoneStatus zs) {
    _endChecks.remove(zs.id)?.cancel();
    final left = zs.remainingSeconds;
    if (!zs.valveOpen || left == null) return;
    final wait = left == 0 ? const Duration(seconds: 1) : Duration(milliseconds: left * 1000 + 300);
    _endChecks[zs.id] = Timer(wait, syncStatus);
  }

  /// Guarda el estado recibido (como mucho cada 30 s) para mostrarlo sin conexión.
  void _rememberStatus(Map<String, dynamic> status) {
    final now = _now();
    _lastSeen = now;
    if (_fromCache) {
      _fromCache = false;
      notifyListeners();
    }
    final last = _lastCacheWrite;
    if (last != null && now.difference(last) < const Duration(seconds: 30)) return;
    _lastCacheWrite = now;
    // La caché es una comodidad: si no se puede guardar, no debe romper el sondeo
    unawaited(_cache.save(status, now).catchError((Object _) {}));
  }

  /// Al abrir la app sin conexión: muestra el último estado guardado
  /// (humedad, lluvia y última decisión del riego inteligente). La válvula no se
  /// restaura: una zona "regando" de hace horas sería engañosa.
  Future<void> restoreFromCache() async {
    final CachedStatus? cached;
    try {
      cached = await _cache.load();
    } catch (_) {
      return;
    }
    if (cached == null || _lastSeen != null) return;
    for (final zs in ZoneStatus.listFromStatus(cached.status)) {
      final z = _zones[zs.id]!;
      z.moisture = zs.moisture;
      z.lastSmart = zs.lastSmart;
    }
    _rain = RainStatus.fromJson(cached.status['rain']);
    _lastSeen = cached.at;
    _fromCache = true;
    notifyListeners();
  }

  /// Si el reloj del programador difiere del teléfono por más de 20 s, lo pone
  /// en hora (máximo un intento por minuto). Un reloj desfasado hace que los
  /// riegos programados lleguen a otra hora que la que ve el usuario.
  void _syncClock(Object? deviceRtc) {
    final now = _now();
    if (!DeviceClock.needsSync(deviceRtc, now)) return;
    final last = _lastClockSync;
    if (last != null && now.difference(last) < const Duration(minutes: 1)) return;
    _lastClockSync = now;
    _device?.syncClock(now);
  }

  /// Para las pruebas: reloj del teléfono simulado.
  @visibleForTesting
  void setClock(DateTime Function() clock) => _now = clock;

  // ── Encender manual ──────────────────────────────────────────────────────
  Future<void> turnOn({int? zone}) async {
    final z = _zones[zone ?? _selectedZone]!;
    if (z.isActive) return;

    // Optimistic UI
    z.status         = IrrigationStatus.active;
    z.manualOverride = true;
    z.scheduledRun   = false;
    z.fault          = false;
    z.startTime      = DateTime.now();
    notifyListeners();

    final ok = await _device?.turnOn(zone: z.id, durationMinutes: 0) ?? false;
    if (!ok) {
      z.status         = IrrigationStatus.error;
      z.manualOverride = false;
      z.startTime      = null;
      notifyListeners();
    }
  }

  // ── Modo prueba rápida ───────────────────────────────────────────────────
  Future<void> turnOnTest({int seconds = 30, int? zone}) async {
    final z = _zones[zone ?? _selectedZone]!;
    if (z.isActive) return;
    z.status         = IrrigationStatus.active;
    z.manualOverride = true;
    z.scheduledRun   = false;
    z.fault          = false;
    z.startTime      = DateTime.now();
    z.endsAt         = z.startTime!.add(Duration(seconds: seconds));
    notifyListeners();

    // El firmware viejo solo entiende minutos (redondeados hacia arriba, mínimo 1);
    // el v3.6 o mayor respeta los segundos exactos (una prueba de 10 s dura 10 s).
    final durationMin = (seconds / 60).ceil().clamp(1, 120);
    final ok = await _device?.turnOn(
          zone: z.id,
          durationMinutes: durationMin,
          durationSeconds: seconds,
        ) ??
        false;
    if (!ok) {
      z.status    = IrrigationStatus.error;
      z.startTime = null;
      notifyListeners();
      return;
    }

    // Al cumplirse el tiempo se APAGA la zona en el ESP32. Antes solo se
    // marcaba como terminada en pantalla: el ESP32 seguía regando y el
    // siguiente sondeo la volvía a marcar activa con el contador en 0.
    Timer(Duration(seconds: seconds), () async {
      if (z.isActive && z.manualOverride) {
        _finishSession(z);
        _ignoreOpenUntil[z.id] = _now().add(const Duration(seconds: 6));
        notifyListeners();
        await _device?.turnOff(zone: z.id);
      }
    });
  }

  // ── Apagar manual ────────────────────────────────────────────────────────
  Future<void> turnOff({int? zone}) async {
    final z = _zones[zone ?? _selectedZone]!;
    if (!z.isActive) return;
    _finishSession(z);
    _ignoreOpenUntil[z.id] = _now().add(const Duration(seconds: 6));
    notifyListeners();
    await _device?.turnOff(zone: z.id);
  }

  /// Interruptor de la pantalla "Zonas de riego".
  Future<void> toggleZone(int id) =>
      _zones[id]!.isActive ? turnOff(zone: id) : turnOn(zone: id);

  // ── Activar desde scheduler interno de Flutter ───────────────────────────
  void activateFromSchedule(int zone) {
    final z = _zones[zone];
    if (z == null) return;
    z.status         = IrrigationStatus.active;
    z.manualOverride = false;
    z.scheduledRun   = true;
    z.startTime      = DateTime.now();
    notifyListeners();
  }

  void _finishSession(ZoneRuntime z) {
    if (z.startTime != null) {
      final dur = DateTime.now().difference(z.startTime!);
      _waterUsageToday += dur.inMinutes * 0.8;
      if (dur.inSeconds >= 10) _sessionsToday++; // solo contar si duró algo
    }
    z.status         = IrrigationStatus.idle;
    z.manualOverride = false;
    z.scheduledRun   = false;
    z.startTime      = null;
    z.endsAt         = null;
    z.stopAt         = null;
  }

  void resetDailyStats() {
    _waterUsageToday = 0;
    _sessionsToday   = 0;
    notifyListeners();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    for (final t in _endChecks.values) {
      t.cancel();
    }
    _device?.removeListener(_onDeviceChanged);
    super.dispose();
  }
}
