import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../models/backup.dart';
import '../models/zone.dart';
import 'preferences_provider.dart';
import 'schedule_provider.dart';

/// Respaldo y restauración de la configuración (Sprint 10, HU-19).
///
/// - Respaldo: programaciones, zonas (nombre, riego inteligente, caudal) y
///   preferencias, en users/{uid}/backups. Se guardan los últimos 5.
/// - Restauración: pide confirmación mostrando qué se reemplaza (la pantalla
///   usa [plan]), escribe las zonas, reemplaza las programaciones y las empuja
///   al ESP32 (el ScheduleSyncer lo hace al cambiar la lista) y reenvía el
///   riego inteligente de cada zona.
class BackupProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore;
  final ScheduleProvider _schedules;
  final PreferencesProvider _prefs;

  /// Reenvía el riego inteligente de una zona al ESP32 (POST /smart).
  final Future<bool> Function(int zone, bool enabled, int threshold)? _pushSmart;

  String? _uid;
  bool _busy = false;
  List<AquaBackup> _backups = [];
  StreamSubscription<String?>? _authSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;

  BackupProvider({
    required ScheduleProvider schedules,
    required PreferencesProvider preferences,
    FirebaseFirestore? firestore,
    Stream<String?>? uidChanges,
    Future<bool> Function(int zone, bool enabled, int threshold)? pushSmart,
  })  : _schedules = schedules,
        _prefs = preferences,
        _pushSmart = pushSmart,
        _firestore = firestore ?? FirebaseFirestore.instance {
    _authSub = (uidChanges ??
            FirebaseAuth.instance.authStateChanges().map((u) => u?.uid))
        .listen(_onUser);
  }

  bool get busy => _busy;
  List<AquaBackup> get backups => List.unmodifiable(_backups);
  AquaBackup? get last => _backups.isEmpty ? null : _backups.first;

  Future<void> _onUser(String? uid) async {
    await _sub?.cancel();
    _uid = uid;
    _backups = [];
    notifyListeners();
    if (uid == null) return;
    _sub = _firestore
        .collection('users/$uid/backups')
        .orderBy('createdAt', descending: true)
        .limit(AquaBackup.maxBackups)
        .snapshots()
        .listen(
      (snap) {
        _backups = [
          for (final d in snap.docs)
            if (AquaBackup.tryParse(d.id, d.data()) case final b?) b,
        ];
        notifyListeners();
      },
      onError: (e) => debugPrint('[Respaldo] Error al leer los respaldos: $e'),
    );
  }

  /// Lo que se reemplazará al restaurar [backup], para mostrarlo antes de confirmar.
  RestorePlan plan(AquaBackup backup) => backup.plan(_schedules.schedules);

  /// Guarda un respaldo de la configuración actual y borra los más antiguos
  /// (se conservan 5). Devuelve un mensaje de error o null.
  Future<String?> create() async {
    final uid = _uid;
    if (uid == null) return 'No hay sesión activa';
    _setBusy(true);
    try {
      final zones = <BackupZone>[];
      for (final id in Zones.ids) {
        final data = (await _firestore.doc('users/$uid/zones/$id').get()).data() ?? const {};
        zones.add(BackupZone(
          id,
          name: data['name'] is String ? data['name'] as String : null,
          smartEnabled: data['smartEnabled'] is bool ? data['smartEnabled'] as bool : null,
          threshold: data['threshold'] is int ? data['threshold'] as int : null,
          flowLpm: data['flowLpm'] is num ? (data['flowLpm'] as num).toDouble() : null,
        ));
      }
      final backup = AquaBackup(
        schedules: _schedules.schedules,
        zones: zones,
        preferences: _prefs.toMap(),
      );
      await _firestore.collection('users/$uid/backups').add({
        ...backup.toMap(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      await _prune(uid);
      return null;
    } catch (e) {
      debugPrint('[Respaldo] Error al respaldar: $e');
      return 'failed';
    } finally {
      _setBusy(false);
    }
  }

  /// Borra los respaldos más allá de los últimos [AquaBackup.maxBackups].
  Future<void> _prune(String uid) async {
    final all = await _firestore
        .collection('users/$uid/backups')
        .orderBy('createdAt', descending: true)
        .get();
    for (final doc in all.docs.skip(AquaBackup.maxBackups)) {
      await doc.reference.delete();
    }
  }

  /// Restaura [backup]: escribe las zonas, reemplaza las programaciones de las
  /// zonas que el respaldo cubre (las demás se conservan), aplica las
  /// preferencias y reenvía el riego inteligente al ESP32. La pantalla debe
  /// llamarlo solo después de que el usuario confirme. Devuelve un mensaje de
  /// error o null.
  Future<String?> restore(AquaBackup backup) async {
    final uid = _uid;
    if (uid == null) return 'No hay sesión activa';
    _setBusy(true);
    try {
      for (final z in backup.zones) {
        final data = <String, dynamic>{
          if (z.name != null) 'name': z.name,
          if (z.smartEnabled != null) 'smartEnabled': z.smartEnabled,
          if (z.threshold != null) 'threshold': z.threshold,
          if (z.flowLpm != null) 'flowLpm': z.flowLpm,
        };
        if (data.isEmpty) continue;
        await _firestore.doc('users/$uid/zones/${z.id}').set({
          ...data,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      await _schedules.replaceAll(backup.mergeSchedules(_schedules.schedules));
      await _prefs.applyMap(backup.preferences);

      for (final z in backup.zones) {
        if (z.smartEnabled != null || z.threshold != null) {
          // El ESP32 puede estar sin conexión: el riego inteligente se
          // reenvía cuando el usuario lo abra; aquí no es motivo de error.
          await _pushSmart?.call(z.id, z.smartEnabled ?? false, z.threshold ?? 60);
        }
      }
      return null;
    } catch (e) {
      debugPrint('[Respaldo] Error al restaurar: $e');
      return 'failed';
    } finally {
      _setBusy(false);
    }
  }

  void _setBusy(bool value) {
    _busy = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}
