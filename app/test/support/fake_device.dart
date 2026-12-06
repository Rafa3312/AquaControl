import 'package:flutter/foundation.dart';
import 'package:irrigation_app/providers/device_provider.dart';

/// DeviceProvider falso: no usa red ni Firebase y guarda los comandos que
/// recibe, para revisar qué se mandó al ESP32.
class FakeDevice extends ChangeNotifier implements DeviceProvider {
  Map<String, dynamic>? status;
  bool commandsOk = true;
  bool connected = true;
  final List<String> commands = [];
  final List<DateTime> clockSyncs = [];
  final List<List<Map<String, dynamic>>> scheduleSyncs = [];

  /// Cuántos envíos de programaciones fallan antes de que uno funcione.
  int scheduleFailures = 0;

  @override
  bool get isConnected => connected;

  @override
  bool get simulando => simulated;
  bool simulated = false;

  /// Simula que el teléfono se conecta o desconecta del programador.
  void setConnected(bool value) {
    connected = value;
    notifyListeners();
  }

  @override
  Future<Map<String, dynamic>?> getStatus() async => status;

  @override
  Future<bool> turnOn({int zone = 1, int durationMinutes = 0, int durationSeconds = 0}) async {
    commands.add('on:$zone:$durationMinutes${durationSeconds > 0 ? ':s$durationSeconds' : ''}');
    return commandsOk;
  }

  @override
  Future<bool> turnOff({int? zone}) async {
    commands.add('off:${zone ?? 'todas'}');
    return commandsOk;
  }

  @override
  Future<bool> syncClock(DateTime phoneLocal) async {
    clockSyncs.add(phoneLocal);
    return true;
  }

  @override
  Future<bool> syncSchedules(List<Map<String, dynamic>> schedules) async {
    scheduleSyncs.add(schedules);
    if (scheduleFailures > 0) {
      scheduleFailures--;
      return false;
    }
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
