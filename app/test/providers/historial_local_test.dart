import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irrigation_app/models/irrigation_record.dart';
import 'package:irrigation_app/models/water_stats.dart';
import 'package:irrigation_app/providers/history_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sin Cloud Function (plan Spark) el historial sale del ESP32: la app lo lee
/// por Wi-Fi (GET /history), lo guarda en el teléfono y lo muestra en Reportes.
void main() {
  late FakeFirebaseFirestore firestore;
  late StreamController<String?> session;
  late HistoryProvider history;

  // Miércoles 21/10/2026 a las 12:00 hora local (= 18:00 UTC)
  final now = DateTime.utc(2026, 10, 21, 18);

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 40));

  /// Un riego como lo manda el firmware: `at` = segundos de la hora LOCAL.
  Map<String, dynamic> riego(String localIso, int zone, String outcome, int seconds,
          {String reason = 'none', bool manual = false}) =>
      {
        'at': DateTime.parse('${localIso}Z').millisecondsSinceEpoch ~/ 1000,
        'zone': zone,
        'outcome': outcome,
        'reason': reason,
        'seconds': seconds,
        'manual': manual,
      };

  Future<Map<String, dynamic>?> Function() respuesta(List<Object?> records) =>
      () async => {'ok': true, 'records': records};

  HistoryProvider nuevo() =>
      HistoryProvider(firestore: firestore, uidChanges: session.stream, clock: () => now);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    firestore = FakeFirebaseFirestore();
    session = StreamController<String?>();
    history = nuevo();
    session.add('u1');
    await settle();
  });

  tearDown(() async {
    history.dispose();
    await session.close();
  });

  group('leer los riegos del ESP32', () {
    test('aparecen en el historial, del más reciente al más antiguo', () async {
      await history.syncFromDevice(respuesta([
        riego('2026-10-21T06:00:00', 1, 'done', 600, reason: 'dry'),
        riego('2026-10-21T10:30:00', 2, 'done', 180, manual: true),
      ]));

      final records = history.records;
      expect(records.map((r) => r.zone), [2, 1]);
      expect(records.first.manual, isTrue);
      expect(records.first.durationLabel, '3 min');
      // 10:30 local = 16:30 UTC
      expect(records.first.startAt, DateTime.utc(2026, 10, 21, 16, 30));
    });

    test('suman a las estadísticas con el caudal de la zona', () async {
      await history.syncFromDevice(respuesta([
        riego('2026-10-21T06:00:00', 1, 'done', 600),
        riego('2026-10-21T07:00:00', 1, 'skipped', 0, reason: 'wet'),
        riego('2026-10-21T08:00:00', 2, 'failed', 0, reason: 'valve'),
      ]));
      history.setPeriod(HistoryPeriod.today);

      final stats = history.stats;
      expect(stats.runs, 1);
      expect(stats.seconds, 600);
      expect(stats.skipped, 1);
      expect(stats.liters, closeTo(80, 0.01)); // 10 min × 8 L/min
    });

    test('un riego de las 23:30 queda en su día (hora local, no UTC)', () async {
      await history.syncFromDevice(respuesta([riego('2026-10-20T23:30:00', 1, 'done', 360)]));
      history.setPeriod(HistoryPeriod.week);

      final dias = DailyStat.fromRecords(history.records);
      expect(dias.single.date, '2026-10-20');
    });

    test('ignora registros inválidos y deja los válidos', () async {
      await history.syncFromDevice(respuesta([
        riego('2026-10-21T06:00:00', 1, 'done', 600),
        {'at': 5, 'zone': 1, 'outcome': 'done', 'reason': 'none', 'seconds': 10, 'manual': false},
        riego('2026-10-21T06:10:00', 9, 'done', 60), // zona que no existe
        riego('2026-10-21T06:20:00', 1, 'inventado', 60),
        'basura',
        null,
      ]));

      expect(history.records, hasLength(1));
    });

    test('si el programador no responde o es un firmware anterior no cambia nada', () async {
      await history.syncFromDevice(respuesta([riego('2026-10-21T06:00:00', 1, 'done', 600)]));

      await history.syncFromDevice(() async => null);
      await history.syncFromDevice(() async => throw Exception('sin red'));
      await history.syncFromDevice(() async => {'ok': true}); // sin "records"

      expect(history.records, hasLength(1));
    });

    test('sin sesión no lee nada', () async {
      session.add(null);
      await settle();

      await history.syncFromDevice(respuesta([riego('2026-10-21T06:00:00', 1, 'done', 600)]));

      expect(history.records, isEmpty);
    });

    test('en la demostración no mezcla datos reales', () async {
      history.enableDemo();
      final demo = history.records.length;

      await history.syncFromDevice(respuesta([riego('2026-10-21T06:00:00', 1, 'done', 600)]));

      expect(history.records.length, demo);
    });
  });

  group('memoria del teléfono', () {
    test('conserva los riegos que el ESP32 ya borró de su memoria circular', () async {
      await history.syncFromDevice(respuesta([riego('2026-10-20T06:00:00', 1, 'done', 600)]));

      // el ESP32 ya no tiene el de ayer, solo el nuevo
      await history.syncFromDevice(respuesta([riego('2026-10-21T06:00:00', 1, 'done', 600)]));

      expect(history.records, hasLength(2));
    });

    test('un riego que llega dos veces no se duplica', () async {
      final mismo = riego('2026-10-21T06:00:00', 1, 'done', 600);
      await history.syncFromDevice(respuesta([mismo]));
      await history.syncFromDevice(respuesta([mismo]));

      expect(history.records, hasLength(1));
    });

    test('descarta lo de hace más de 12 meses', () async {
      await history.syncFromDevice(respuesta([riego('2025-09-01T06:00:00', 1, 'done', 600)]));
      await history.syncFromDevice(respuesta([riego('2026-10-21T06:00:00', 1, 'done', 600)]));
      history.setPeriod(HistoryPeriod.year);

      expect(history.records, hasLength(1));
    });

    test('al reabrir la app se recuperan sin conectarse al ESP32', () async {
      await history.syncFromDevice(respuesta([riego('2026-10-21T06:00:00', 1, 'done', 600)]));

      final otro = HistoryProvider(
        firestore: firestore,
        uidChanges: Stream.value('u1'),
        clock: () => now,
      );
      await settle();

      expect(otro.records, hasLength(1));
      expect(otro.records.single.seconds, 600);
      otro.dispose();
    });

    test('cada cuenta tiene el suyo', () async {
      await history.syncFromDevice(respuesta([riego('2026-10-21T06:00:00', 1, 'done', 600)]));

      session.add('u2');
      await settle();

      expect(history.records, isEmpty);
    });

    test('al eliminar la cuenta se borra también del teléfono', () async {
      await history.syncFromDevice(respuesta([riego('2026-10-21T06:00:00', 1, 'done', 600)]));

      await history.clearLocal();
      expect(history.records, isEmpty);

      final otro = HistoryProvider(
        firestore: firestore,
        uidChanges: Stream.value('u1'),
        clock: () => now,
      );
      await settle();
      expect(otro.records, isEmpty);
      otro.dispose();
    });

    test('un historial guardado ilegible se ignora', () async {
      SharedPreferences.setMockInitialValues({'history_local_u1': 'no es json'});

      final otro = HistoryProvider(
        firestore: firestore,
        uidChanges: Stream.value('u1'),
        clock: () => now,
      );
      await settle();

      expect(otro.records, isEmpty);
      otro.dispose();
    });
  });

  group('mezcla con Firestore', () {
    Future<void> enFirestore(String id, String localIso, int seconds) {
      final instant = DateTime.parse('${localIso}Z').add(const Duration(hours: 6));
      return firestore.doc('users/u1/history/$id').set({
        'startAt': Timestamp.fromDate(instant),
        'date': localIso.substring(0, 10),
        'zone': 1,
        'outcome': 'done',
        'reason': 'none',
        'seconds': seconds,
        'manual': false,
      });
    }

    test('el mismo riego por los dos caminos sale una sola vez (gana Firestore)', () async {
      final r = riego('2026-10-21T06:00:00', 1, 'done', 600);
      await enFirestore('${r['at']}_1_done', '2026-10-21T06:00:00', 590);
      await settle();

      await history.syncFromDevice(respuesta([r]));

      expect(history.records, hasLength(1));
      expect(history.records.single.seconds, 590);
    });

    test('un día que ya tiene resumen en la nube no se suma dos veces', () async {
      await firestore.doc('users/u1/dailyStats/2026-10-21').set({
        'date': '2026-10-21',
        'zones': {
          '1': {'runs': 1, 'seconds': 600, 'skipped': 0},
        },
      });
      await settle();
      history.setPeriod(HistoryPeriod.today);

      await history.syncFromDevice(respuesta([riego('2026-10-21T06:00:00', 1, 'done', 600)]));

      expect(history.stats.runs, 1);
      expect(history.stats.seconds, 600);
    });
  });

  group('IrrigationRecord y DailyStat', () {
    test('fromDevice y toJson son inversos y el id coincide con el de la función', () {
      final json = riego('2026-10-21T06:00:00', 2, 'reduced', 300, reason: 'near');

      final r = IrrigationRecord.fromDevice(json)!;

      expect(r.id, '${json['at']}_2_reduced');
      expect(r.toJson(), json);
    });

    test('fromRecords suma solo los riegos con agua y cuenta lo ahorrado', () {
      final registros = [
        riego('2026-10-21T06:00:00', 1, 'done', 600),
        riego('2026-10-21T18:00:00', 1, 'reduced', 300),
        riego('2026-10-21T19:00:00', 1, 'cancelled', 0, reason: 'rain'),
        riego('2026-10-21T20:00:00', 2, 'postponed', 0, reason: 'rain'),
      ].map(IrrigationRecord.fromDevice).whereType<IrrigationRecord>();

      final dia = DailyStat.fromRecords(registros).single;

      expect(dia.zones[1]!.runs, 2);
      expect(dia.zones[1]!.seconds, 900);
      expect(dia.zones[1]!.skipped, 1);
      expect(dia.zones[2]!.runs, 0);
      expect(dia.zones[2]!.skipped, 0);
    });
  });
}
