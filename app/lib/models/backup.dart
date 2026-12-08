import 'package:cloud_firestore/cloud_firestore.dart';
import 'schedule.dart';
import 'smart_irrigation.dart';
import 'zone.dart';

/// Configuración de una zona dentro de un respaldo.
class BackupZone {
  final int id;
  final String? name;
  final bool? smartEnabled;
  final int? threshold;
  final double? flowLpm;
  const BackupZone(this.id, {this.name, this.smartEnabled, this.threshold, this.flowLpm});

  Map<String, dynamic> toMap() => {
        'id': id,
        if (name != null) 'name': name,
        if (smartEnabled != null) 'smartEnabled': smartEnabled,
        if (threshold != null) 'threshold': threshold,
        if (flowLpm != null) 'flowLpm': flowLpm,
      };

  /// null si la zona no es válida; los campos inválidos se descartan.
  static BackupZone? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! int || !Zones.isValid(id)) return null;
    final name = raw['name'];
    final threshold = raw['threshold'];
    final flow = raw['flowLpm'];
    return BackupZone(
      id,
      name: name is String && Zones.validateName(name) == null ? name.trim() : null,
      smartEnabled: raw['smartEnabled'] is bool ? raw['smartEnabled'] as bool : null,
      threshold: threshold is int && SmartSettings.validateThreshold(threshold) == null ? threshold : null,
      flowLpm: flow is num && Zones.validateFlow(flow.toDouble()) == null ? flow.toDouble() : null,
    );
  }
}

/// Lo que se va a reemplazar al restaurar (se muestra antes de confirmar).
class RestorePlan {
  final int schedulesReplaced;
  final int schedulesKept;
  final int zonesReplaced;
  const RestorePlan(this.schedulesReplaced, this.schedulesKept, this.zonesReplaced);
}

/// Respaldo de la configuración (Sprint 10, HU-19): programaciones, zonas
/// (nombre, riego inteligente, caudal) y preferencias. Se guardan los últimos
/// [maxBackups] en users/{uid}/backups.
class AquaBackup {
  /// 1 = antes de las zonas (Sprint 5), 2 = con zonas y preferencias.
  static const int schemaVersion = 2;
  static const int maxBackups = 5;

  final String id;
  final DateTime? createdAt;
  final int version;
  final List<Schedule> schedules;
  final List<BackupZone> zones;
  final Map<String, dynamic> preferences;

  const AquaBackup({
    this.id = '',
    this.createdAt,
    this.version = schemaVersion,
    this.schedules = const [],
    this.zones = const [],
    this.preferences = const {},
  });

  Map<String, dynamic> toMap() => {
        'schemaVersion': version,
        'schedules': [for (final s in schedules) s.toJson()],
        'zones': [for (final z in zones) z.toMap()],
        'preferences': preferences,
      };

  /// Lee un respaldo de cualquier versión. Los de la versión 1 no traen zonas:
  /// sus programaciones eran de la zona 1.
  static AquaBackup? tryParse(String id, Map<String, dynamic> data) {
    final version = data['schemaVersion'];
    if (version is! int || version < 1 || version > schemaVersion) return null;

    final schedules = <Schedule>[];
    for (final raw in (data['schedules'] as List?) ?? const []) {
      try {
        if (raw is Map) schedules.add(Schedule.fromJson(Map<String, dynamic>.from(raw)));
      } catch (_) {
        // programación dañada: se omite sin romper el respaldo
      }
    }
    final zones = <BackupZone>[
      for (final raw in (data['zones'] as List?) ?? const [])
        if (BackupZone.tryParse(raw) case final z?) z,
    ];
    final created = data['createdAt'];
    final prefs = data['preferences'];
    return AquaBackup(
      id: id,
      createdAt: created is Timestamp ? created.toDate() : created is DateTime ? created : null,
      version: version,
      schedules: schedules,
      zones: zones,
      preferences: prefs is Map ? Map<String, dynamic>.from(prefs) : const {},
    );
  }

  /// Zonas que el respaldo cubre: las que trae y las de sus programaciones. Un
  /// respaldo anterior a las zonas (versión 1) cubre solo la zona 1.
  Set<int> get coveredZones {
    final covered = <int>{for (final z in zones) z.id, for (final s in schedules) s.zone};
    if (version < 2 && covered.isEmpty) covered.add(1);
    return covered;
  }

  /// Programaciones resultantes: las del respaldo para las zonas que cubre y,
  /// sin tocarlas, las de las demás zonas. Así restaurar un respaldo anterior
  /// a la Zona 2 ya no borra las programaciones de esa zona.
  List<Schedule> mergeSchedules(List<Schedule> current) {
    final covered = coveredZones;
    return [
      ...schedules,
      for (final s in current)
        if (!covered.contains(s.zone)) s,
    ];
  }

  /// Qué se va a reemplazar y qué se conserva, para mostrarlo antes de confirmar.
  RestorePlan plan(List<Schedule> current) {
    final covered = coveredZones;
    return RestorePlan(
      current.where((s) => covered.contains(s.zone)).length,
      current.where((s) => !covered.contains(s.zone)).length,
      zones.length,
    );
  }
}
