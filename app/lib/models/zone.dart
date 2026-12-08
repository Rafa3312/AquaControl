import 'smart_irrigation.dart';

/// Zonas de riego que controla el programador (una válvula por zona).
class Zones {
  /// Debe coincidir con ZONE_COUNT del firmware.
  static const int count = 2;

  /// Longitud máxima del nombre (igual que en las reglas de Firestore).
  static const int maxNameLength = 30;

  static List<int> get ids => List.generate(count, (i) => i + 1);

  static bool isValid(int id) => id >= 1 && id <= count;

  static String defaultName(int id) => 'Zona $id';

  /// Caudal por defecto (L/min), el nominal del fabricante. Medido con una
  /// cubeta suele ser menor, por eso cada zona lo puede ajustar (Sprint 8).
  static const double defaultFlowLpm = 8.0;
  static const double minFlowLpm = 1.0;
  static const double maxFlowLpm = 30.0;

  /// Devuelve un mensaje de error o null si el caudal es válido.
  static String? validateFlow(double? flow) {
    if (flow == null || flow.isNaN) return 'Escribe el caudal en litros por minuto';
    if (flow < minFlowLpm || flow > maxFlowLpm) {
      return 'El caudal debe estar entre ${minFlowLpm.toStringAsFixed(0)} y '
          '${maxFlowLpm.toStringAsFixed(0)} L/min';
    }
    return null;
  }

  /// Devuelve un mensaje de error o null si el nombre es válido.
  static String? validateName(String name) {
    final value = name.trim();
    if (value.isEmpty) return 'Escribe un nombre para la zona';
    if (value.length > maxNameLength) {
      return 'Máximo $maxNameLength caracteres';
    }
    return null;
  }
}

/// Estado de una zona tal como lo reporta el ESP32 en GET /status.
class ZoneStatus {
  final int id;
  final bool valveOpen;
  final bool manual;
  final bool fault;
  final String? stopAt;

  /// Segundos que lleva regando y segundos que faltan (firmware v3.9 o mayor;
  /// null con uno anterior o sin hora de fin).
  final int? elapsedSeconds;
  final int? remainingSeconds;
  final MoistureReading? moisture;  // firmware v3.3+ con sensor de humedad
  final SmartRecord? lastSmart;     // última decisión del riego inteligente

  const ZoneStatus({
    required this.id,
    required this.valveOpen,
    this.manual = false,
    this.fault = false,
    this.stopAt,
    this.elapsedSeconds,
    this.remainingSeconds,
    this.moisture,
    this.lastSmart,
  });

  static int? _seconds(Object? value) =>
      value is int && value >= 0 ? value : null;

  /// Lee el arreglo "zones" de /status. Si el firmware es anterior a la
  /// versión multizona (sin "zones"), toma "valve" como el estado de la zona 1.
  static List<ZoneStatus> listFromStatus(Map<String, dynamic> status) {
    final byId = {
      for (final id in Zones.ids) id: ZoneStatus(id: id, valveOpen: false),
    };

    final raw = status['zones'];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        final id = item['id'];
        if (id is! int || !Zones.isValid(id)) continue;
        byId[id] = ZoneStatus(
          id: id,
          valveOpen: item['valve'] == true,
          manual: item['manual'] == true,
          fault: item['fault'] == true,
          stopAt: item['stopAt'] as String?,
          elapsedSeconds: _seconds(item['elapsed']),
          remainingSeconds: _seconds(item['remaining']),
          moisture: MoistureReading.fromJson(item['moisture']),
          lastSmart: SmartRecord.fromJson(item['lastSmart']),
        );
      }
    } else {
      byId[1] = ZoneStatus(
        id: 1,
        valveOpen: status['valve'] == true,
        manual: status['manual'] == true,
        stopAt: status['stopAt'] as String?,
      );
    }
    return byId.values.toList();
  }
}
