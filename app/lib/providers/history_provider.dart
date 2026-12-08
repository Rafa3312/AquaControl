import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/irrigation_record.dart';
import '../models/water_stats.dart';
import '../models/zone.dart';
import '../utils/demo_history.dart';

/// Historial de riegos y estadísticas de consumo (Sprint 8, HU-14 y HU-16).
///
/// - Historial: lee users/{uid}/history (un documento por riego), que escribe
///   la Cloud Function deviceHistory con lo que guarda el ESP32.
/// - Estadísticas: lee users/{uid}/dailyStats (un resumen por día). Así un año
///   son ~365 lecturas y no miles de riegos.
/// - Sin Cloud Function (plan Spark): el firmware v4.0 responde GET /history con
///   los riegos de su memoria; la app los lee por Wi-Fi local, los guarda en el
///   teléfono y los mezcla con los de Firestore (mismo id: no se repiten).
/// - Litros: son una estimación (minutos × caudal de la zona). El caudal de
///   cada zona se guarda en users/{uid}/zones/{id}.flowLpm y se puede ajustar.
class HistoryProvider extends ChangeNotifier {
  /// Máximo de riegos que se cargan en la lista del historial.
  static const int listLimit = 200;

  final FirebaseFirestore _firestore;
  final DateTime Function() _clock;

  HistoryPeriod _period = HistoryPeriod.week;
  int? _zone;
  String? _uid;
  bool _loading = false;
  String? _error;

  List<IrrigationRecord> _records = [];
  List<DailyStat> _days = [];

  /// Riegos leídos del ESP32 (guardados también en el teléfono).
  List<IrrigationRecord> _local = [];
  static const int _localLimit = 1000;
  static const Duration _localRetention = Duration(days: 365);
  final Map<int, double> _flows = {};

  // Modo demostración: datos simulados solo en memoria (no toca Firestore)
  DemoHistory? _demo;

  StreamSubscription<String?>? _authSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _historySub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _dailySub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _zonesSub;

  /// [firestore], [uidChanges] y [clock] se inyectan en las pruebas; en la
  /// app se usan Firestore, la sesión de Firebase Auth y la hora del teléfono.
  HistoryProvider({
    FirebaseFirestore? firestore,
    Stream<String?>? uidChanges,
    DateTime Function()? clock,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _clock = clock ?? DateTime.now {
    _authSub = (uidChanges ??
            FirebaseAuth.instance.authStateChanges().map((u) => u?.uid))
        .listen(_onUser);
  }

  HistoryPeriod get period => _period;
  int? get zoneFilter => _zone;
  bool get loading => _loading;
  String? get error => _error;
  bool get signedIn => _uid != null;

  /// Riegos del periodo (y de la zona elegida), del más reciente al más antiguo.
  List<IrrigationRecord> get records => List.unmodifiable(
        _source.where((r) => _zone == null || r.zone == _zone),
      );

  /// Modo demostración: la pantalla muestra 6 meses de riegos simulados.
  bool get demo => _demo != null;

  /// Riegos del periodo: los de Firestore o, en demostración, los simulados
  /// del mismo periodo.
  List<IrrigationRecord> get _source {
    final start = _period.range(_clock()).startInstant;
    final demo = _demo;
    if (demo != null) {
      return demo.records.where((r) => !r.startAt.isBefore(start)).take(listLimit).toList();
    }
    if (_local.isEmpty) return _records;
    // los de Firestore ganan si un riego llega por los dos caminos
    final byId = {
      for (final r in _local)
        if (!r.startAt.isBefore(start)) r.id: r,
      for (final r in _records) r.id: r,
    };
    final all = byId.values.toList()..sort((a, b) => b.startAt.compareTo(a.startAt));
    return all.take(listLimit).toList();
  }

  /// Resúmenes por día: los de Firestore y, para los días que no tienen, los
  /// calculados con los riegos leídos del ESP32.
  List<DailyStat> get _allDays {
    if (_local.isEmpty) return _days;
    final have = {for (final d in _days) d.date};
    return [
      ..._days,
      for (final d in DailyStat.fromRecords(_local))
        if (!have.contains(d.date)) d,
    ];
  }

  /// Si la lista llegó al límite: puede haber riegos más antiguos sin mostrar.
  bool get truncated => _source.length >= listLimit;

  /// Caudal (L/min) de una zona: el ajustado o el nominal.
  double flowOf(int zone) => _flows[zone] ?? Zones.defaultFlowLpm;

  /// Estadísticas del periodo y la zona elegidos.
  WaterStats get stats => WaterStats.compute(
        period: _period,
        now: _clock(),
        days: _demo?.days ?? _allDays,
        flowLpm: {for (final z in Zones.ids) z: flowOf(z)},
        zone: _zone,
      );

  void setPeriod(HistoryPeriod period) {
    if (period == _period) return;
    _period = period;
    _subscribe();
    notifyListeners();
  }

  /// Lee los riegos que guarda el ESP32 ([fetch] es GET /history), los junta
  /// con los que ya estaban en el teléfono y los guarda. Sin respuesta (otra
  /// red, firmware anterior a v4.0) no cambia nada.
  Future<void> syncFromDevice(Future<Map<String, dynamic>?> Function() fetch) async {
    final uid = _uid;
    if (uid == null || _demo != null) return;
    final Map<String, dynamic>? res;
    try {
      res = await fetch();
    } catch (_) {
      return;
    }
    final raw = res?['records'];
    if (raw is! List || uid != _uid) return;

    final fresh = [
      for (final r in raw)
        if (IrrigationRecord.fromDevice(r) case final x?) x,
    ];
    // La memoria del ESP32 es circular (48 riegos): los más viejos que ya no
    // están allí se conservan en el teléfono hasta 12 meses.
    final oldest = _clock().subtract(_localRetention);
    final merged = {
      for (final r in _local)
        if (r.startAt.isAfter(oldest)) r.id: r,
      for (final r in fresh) r.id: r,
    }.values.toList()
      ..sort((a, b) => b.startAt.compareTo(a.startAt));
    final next = merged.take(_localLimit).toList();
    if (_sameIds(next, _local)) return;
    _local = next;
    notifyListeners();
    await _saveLocal(uid);
  }

  static bool _sameIds(List<IrrigationRecord> a, List<IrrigationRecord> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  String _localKey(String uid) => 'history_local_$uid';

  Future<void> _saveLocal(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_localKey(uid), jsonEncode([for (final r in _local) r.toJson()]));
    } catch (e) {
      debugPrint('[Historial] No se pudo guardar el historial local: $e');
    }
  }

  Future<void> _loadLocal(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_localKey(uid));
      if (raw == null || uid != _uid) return;
      final list = jsonDecode(raw);
      if (list is! List) return;
      _local = [
        for (final r in list)
          if (IrrigationRecord.fromDevice(r) case final x?) x,
      ];
      notifyListeners();
    } catch (_) {
      // sin historial guardado o ilegible: se vuelve a leer del ESP32
    }
  }

  /// Borra el historial guardado en este teléfono (al eliminar la cuenta).
  Future<void> clearLocal() async {
    final uid = _uid;
    _local = [];
    notifyListeners();
    if (uid == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_localKey(uid));
    } catch (_) {}
  }

  /// Carga datos simulados (6 meses) para la demostración del Sprint 8. No
  /// escribe en Firestore: se descartan al salir o al cerrar sesión.
  void enableDemo() {
    _historySub?.cancel();
    _dailySub?.cancel();
    _demo = DemoHistory.generate(now: _clock());
    _loading = false;
    _error = null;
    notifyListeners();
  }

  /// Vuelve a los datos reales del usuario.
  void disableDemo() {
    if (_demo == null) return;
    _demo = null;
    _subscribe();
    notifyListeners();
  }

  void setZone(int? zone) {
    if (zone == _zone) return;
    _zone = zone;
    notifyListeners();
  }

  /// Guarda el caudal medido de una zona. Devuelve un mensaje de error o null.
  Future<String?> setFlow(int zone, double? flow) async {
    final error = Zones.validateFlow(flow);
    if (error != null) return error;
    if (!Zones.isValid(zone)) return 'Zona inválida';
    if (_demo != null) {
      _flows[zone] = flow!; // demostración: el caudal no se guarda en Firestore
      notifyListeners();
      return null;
    }
    final uid = _uid;
    if (uid == null) return 'No hay sesión activa';
    try {
      await _firestore.doc('users/$uid/zones/$zone').set({
        'flowLpm': flow,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      return 'No se pudo guardar el caudal. Revisa tu conexión.';
    }
    _flows[zone] = flow!;
    notifyListeners();
    return null;
  }

  Future<void> _onUser(String? uid) async {
    await _zonesSub?.cancel();
    _uid = uid;
    _demo = null;
    _records = [];
    _days = [];
    _local = [];
    _flows.clear();
    _error = null;
    notifyListeners();
    if (uid == null) {
      await _historySub?.cancel();
      await _dailySub?.cancel();
      _loading = false;
      return;
    }

    _zonesSub = _firestore.collection('users/$uid/zones').snapshots().listen(
      (snap) {
        _flows.clear();
        for (final doc in snap.docs) {
          final id = int.tryParse(doc.id);
          final flow = doc.data()['flowLpm'];
          if (id != null && Zones.isValid(id) && flow is num && Zones.validateFlow(flow.toDouble()) == null) {
            _flows[id] = flow.toDouble();
          }
        }
        notifyListeners();
      },
      onError: (e) => debugPrint('[Historial] Error al leer los caudales: $e'),
    );
    _subscribe();
    await _loadLocal(uid);
  }

  /// (Re)suscribe el historial y los resúmenes al periodo elegido.
  void _subscribe() {
    final uid = _uid;
    _historySub?.cancel();
    _dailySub?.cancel();
    if (uid == null || _demo != null) return;

    final range = _period.range(_clock());
    _loading = true;
    _error = null;

    _historySub = _firestore
        .collection('users/$uid/history')
        .where('startAt', isGreaterThanOrEqualTo: Timestamp.fromDate(range.startInstant))
        .orderBy('startAt', descending: true)
        .limit(listLimit)
        .snapshots()
        .listen(
          (snap) {
            _records = [
              for (final d in snap.docs)
                if (IrrigationRecord.tryParse(d.id, d.data()) case final r?) r,
            ];
            _loading = false;
            notifyListeners();
          },
          onError: _onError,
        );

    _dailySub = _firestore
        .collection('users/$uid/dailyStats')
        .where('date', isGreaterThanOrEqualTo: range.firstKey)
        .where('date', isLessThanOrEqualTo: range.lastKey)
        .snapshots()
        .listen(
          (snap) {
            _days = [
              for (final d in snap.docs)
                if (DailyStat.tryParse(d.id, d.data()) case final s?) s,
            ];
            notifyListeners();
          },
          onError: _onError,
        );
  }

  void _onError(Object e) {
    debugPrint('[Historial] Error al leer el historial: $e');
    _loading = false;
    _error = 'No se pudo cargar el historial. Revisa tu conexión.';
    notifyListeners();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _historySub?.cancel();
    _dailySub?.cancel();
    _zonesSub?.cancel();
    super.dispose();
  }
}
