import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irrigation_app/models/alert_catalog.dart';
import 'package:irrigation_app/models/irrigation_notification.dart';
import 'package:irrigation_app/providers/irrigation_provider.dart';
import 'package:irrigation_app/providers/notification_provider.dart';
import 'package:irrigation_app/screens/home/widgets/offline_banner.dart';
import 'package:irrigation_app/screens/notifications/alert_detail_screen.dart';
import 'package:irrigation_app/services/push_messaging.dart';
import 'package:irrigation_app/services/status_cache.dart';
import 'package:irrigation_app/theme/app_theme.dart';
import 'package:irrigation_app/utils/time_ago.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../support/fake_device.dart';

class _NoPush implements PushMessaging {
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<String?> getToken() async => null;
  @override
  Future<void> deleteToken() async {}
  @override
  Stream<String> get onTokenRefresh => const Stream.empty();
}

/// Sprint 9: alertas de fallas (HU-12) y modo sin conexión (HU-13).
void main() {
  group('avisos de falla', () {
    Map<String, dynamic> doc(String type, {String? level, bool? resolved}) => {
          'type': type,
          'zone': type == 'offline' || type == 'online' ? 0 : 1,
          'zoneName': 'Jardín',
          if (level != null) 'level': level,
          if (resolved != null) 'resolved': resolved,
        };

    test('lee los tipos nuevos: sin conexión y reconectado', () {
      expect(IrrigationNotification.fromMap('a', doc('offline')).kind, NotificationKind.offline);
      expect(IrrigationNotification.fromMap('b', doc('online')).kind, NotificationKind.online);
      expect(IrrigationNotification.fromMap('a', {'type': 'offline'}).title, 'Programador sin conexión');
      expect(IrrigationNotification.fromMap('b', {'type': 'online'}).title, 'Programador reconectado');
    });

    test('la severidad viene del documento o, si falta, del tipo de falla', () {
      expect(IrrigationNotification.fromMap('a', doc('fail', level: 'critical')).level, AlertLevel.critical);
      expect(IrrigationNotification.fromMap('a', doc('sensor', level: 'warning')).level, AlertLevel.warning);
      expect(IrrigationNotification.fromMap('a', doc('start', level: 'info')).level, AlertLevel.info);
      expect(IrrigationNotification.fromMap('a', doc('fail')).level, AlertLevel.critical);
      expect(IrrigationNotification.fromMap('a', doc('offline')).level, AlertLevel.critical);
      expect(IrrigationNotification.fromMap('a', doc('sensor')).level, AlertLevel.warning);
      expect(IrrigationNotification.fromMap('a', doc('rainsensor')).level, AlertLevel.warning);
      expect(IrrigationNotification.fromMap('a', doc('end')).level, AlertLevel.info);
      expect(IrrigationNotification.fromMap('a', doc('fail', level: 'rara')).level, AlertLevel.critical);
    });

    test('solo las fallas sin resolver piden atención', () {
      expect(IrrigationNotification.fromMap('a', doc('fail')).needsAttention, isTrue);
      expect(IrrigationNotification.fromMap('a', doc('offline')).needsAttention, isTrue);
      expect(IrrigationNotification.fromMap('a', doc('fail', resolved: true)).needsAttention, isFalse);
      expect(IrrigationNotification.fromMap('a', doc('start')).needsAttention, isFalse);
      expect(IrrigationNotification.fromMap('a', doc('online')).isFailure, isFalse);
    });

    test('cada falla tiene explicación y pasos; los avisos normales no', () {
      for (final kind in [
        NotificationKind.fail,
        NotificationKind.sensor,
        NotificationKind.rainSensor,
        NotificationKind.offline,
      ]) {
        final info = AlertCatalog.of(kind)!;
        expect(info.name, isNotEmpty, reason: '$kind');
        expect(info.whatHappened, isNotEmpty);
        expect(info.steps.length, greaterThanOrEqualTo(2));
      }
      expect(AlertCatalog.of(NotificationKind.start), isNull);
      expect(AlertCatalog.of(NotificationKind.online), isNull);
      expect(AlertCatalog.levelLabel(AlertLevel.critical), 'Crítica');
      expect(AlertCatalog.levelLabel(AlertLevel.warning), 'Advertencia');
      expect(AlertCatalog.levelLabel(AlertLevel.info), 'Informativa');
    });

    test('la falla de conexión aclara que los riegos programados continúan', () {
      expect(AlertCatalog.of(NotificationKind.offline)!.whatHappened, contains('siguen ejecutándose'));
    });
  });

  group('marcar como resuelta', () {
    late FakeFirebaseFirestore firestore;
    late StreamController<String?> session;
    late NotificationProvider provider;

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

    setUp(() async {
      firestore = FakeFirebaseFirestore();
      session = StreamController<String?>.broadcast();
      provider = NotificationProvider(
          firestore: firestore, uidChanges: session.stream, messaging: _NoPush(), supported: true);
      for (final (i, type) in ['fail', 'offline', 'start'].indexed) {
        await firestore.doc('users/u1/notifications/n$i').set({
          'type': type,
          'zone': 1,
          'zoneName': 'Jardín',
          'createdAt': Timestamp.fromDate(DateTime.utc(2026, 10, 28, 12, i)),
          'resolved': false,
        });
      }
      session.add('u1');
      await settle();
    });

    tearDown(() async {
      provider.dispose();
      await session.close();
    });

    test('el distintivo de la campana cuenta las fallas sin resolver', () {
      expect(provider.failureCount, 2); // fail y offline (start no es falla)
    });

    test('al marcarla como resuelta se guarda y deja de contar', () async {
      final error = await provider.resolve('n0');
      await settle();

      expect(error, isNull);
      final saved = (await firestore.doc('users/u1/notifications/n0').get()).data()!;
      expect(saved['resolved'], isTrue);
      expect(saved['resolvedAt'], isNotNull);
      expect(provider.failureCount, 1);
      expect(provider.items.firstWhere((n) => n.id == 'n0').resolved, isTrue);
    });

    test('sin sesión o con un aviso que no existe devuelve un error claro', () async {
      expect(await provider.resolve('no-existe'), isNotNull);
      session.add(null);
      await settle();
      expect(await provider.resolve('n0'), 'No hay sesión activa');
    });
  });

  group('pantalla de detalle de alerta', () {
    late FakeFirebaseFirestore firestore;
    late StreamController<String?> session;
    late NotificationProvider provider;

    setUp(() async {
      firestore = FakeFirebaseFirestore();
      session = StreamController<String?>.broadcast();
      provider = NotificationProvider(
          firestore: firestore, uidChanges: session.stream, messaging: _NoPush(), supported: true);
      await firestore.doc('users/u1/notifications/f1').set({
        'type': 'fail',
        'zone': 1,
        'zoneName': 'Jardín',
        'level': 'critical',
        'createdAt': Timestamp.fromDate(DateTime(2026, 10, 28, 6, 5)),
      });
    });

    tearDown(() async {
      provider.dispose();
      await session.close();
    });

    Future<void> open(WidgetTester tester, String id) async {
      await tester.binding.setSurfaceSize(const Size(400, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(ChangeNotifierProvider<NotificationProvider>.value(
        value: provider,
        child: MaterialApp(theme: AppTheme.darkTheme, home: AlertDetailScreen(notificationId: id)),
      ));
      session.add('u1');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }

    testWidgets('muestra tipo, severidad, zona, hora y qué hacer', (tester) async {
      await open(tester, 'f1');

      expect(find.text('Detalle de alerta'), findsOneWidget);
      expect(find.text('Válvula atascada o desconectada'), findsOneWidget);
      expect(find.text('Crítica'), findsOneWidget);
      expect(find.textContaining('Jardín'), findsOneWidget);
      expect(find.textContaining('28/10/2026 · 06:05'), findsOneWidget);
      expect(find.text('QUÉ HACER'), findsOneWidget);
      expect(find.textContaining('cable de la válvula'), findsOneWidget);
      expect(find.text('Marcar como resuelta'), findsOneWidget);
    });

    testWidgets('el botón marca la alerta como resuelta y desaparece', (tester) async {
      await open(tester, 'f1');

      await tester.tap(find.text('Marcar como resuelta'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();

      expect(find.text('Resuelta'), findsOneWidget);
      expect(find.text('Marcar como resuelta'), findsNothing);
      expect((await firestore.doc('users/u1/notifications/f1').get()).data()!['resolved'], isTrue);
    });

    testWidgets('una alerta que ya no existe no rompe la pantalla', (tester) async {
      await open(tester, 'borrada');
      expect(find.text('Esta alerta ya no está disponible.'), findsOneWidget);
    });
  });

  group('modo sin conexión en la app', () {
    late IrrigationProvider irrigation;
    late FakeDevice device;
    var now = DateTime(2026, 10, 29, 12, 0);

    final status = {
      'zones': [
        {
          'id': 1,
          'valve': true,
          'moisture': {'valid': true, 'raw': 1800, 'percent': 66},
          'smart': {'enabled': true, 'threshold': 60},
          'lastSmart': {'reason': 'wet', 'percent': 66, 'at': '06:00'},
        },
      ],
      'rain': {'valid': true, 'raw': 1500, 'raining': true},
    };

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      now = DateTime(2026, 10, 29, 12, 0);
      irrigation = IrrigationProvider()..setClock(() => now);
      device = FakeDevice();
      irrigation.setDeviceProvider(device);
    });

    tearDown(() => irrigation.dispose());

    test('guarda el último estado recibido y la hora en que llegó', () async {
      device.status = status;

      await irrigation.syncStatus();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(irrigation.lastSeen, now);
      final cached = await StatusCache().load();
      expect(cached!.at, now);
      expect(cached.status['rain'], isNotNull);
    });

    test('al abrir sin conexión muestra la humedad, la lluvia y la última decisión guardadas', () async {
      await StatusCache().save(status, DateTime(2026, 10, 29, 11, 0));

      await irrigation.restoreFromCache();

      expect(irrigation.showingCache, isTrue);
      expect(irrigation.lastSeen, DateTime(2026, 10, 29, 11, 0));
      expect(irrigation.zone(1).moisture?.percent, 66);
      expect(irrigation.zone(1).lastSmart?.reason, isNotNull);
      expect(irrigation.rain?.raining, isTrue);
      expect(irrigation.zone(1).isActive, isFalse, reason: 'la válvula guardada de hace horas no se restaura');
    });

    test('cuando el programador responde de nuevo deja de mostrar la caché', () async {
      await StatusCache().save(status, DateTime(2026, 10, 29, 11, 0));
      await irrigation.restoreFromCache();
      expect(irrigation.showingCache, isTrue);

      device.status = status;
      await irrigation.syncStatus();

      expect(irrigation.showingCache, isFalse);
      expect(irrigation.lastSeen, now);
    });

    test('sin nada guardado, o con la caché dañada, no pasa nada', () async {
      await irrigation.restoreFromCache();
      expect(irrigation.lastSeen, isNull);

      SharedPreferences.setMockInitialValues({'last_status_v1': 'no es json'});
      await irrigation.restoreFromCache();
      expect(irrigation.lastSeen, isNull);
      expect(await StatusCache().load(), isNull);

      SharedPreferences.setMockInitialValues({'last_status_v1': '{"at":"x","status":{}}'});
      expect(await StatusCache().load(), isNull);
    });

    test('la caché se puede borrar', () async {
      await StatusCache().save(status, now);
      await StatusCache().clear();
      expect(await StatusCache().load(), isNull);
    });

    test('no escribe la caché más de una vez cada 30 s', () async {
      device.status = status;
      await irrigation.syncStatus();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      now = now.add(const Duration(seconds: 10));
      device.status = {'zones': []};
      await irrigation.syncStatus();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final cached = await StatusCache().load();
      expect(cached!.at, DateTime(2026, 10, 29, 12, 0)); // la de hace 10 s no sobrescribió
    });

    test('formatea cuánto lleva sin conexión', () {
      final t = DateTime(2026, 10, 29, 12, 0);
      expect(timeAgo(null, t), 'nunca');
      expect(timeAgo(t.subtract(const Duration(seconds: 59)), t), 'hace un momento');
      expect(timeAgo(t.subtract(const Duration(minutes: 1)), t), 'hace 1 min');
      expect(timeAgo(t.subtract(const Duration(minutes: 59)), t), 'hace 59 min');
      expect(timeAgo(t.subtract(const Duration(hours: 1)), t), 'hace 1 h');
      expect(timeAgo(t.subtract(const Duration(hours: 23)), t), 'hace 23 h');
      expect(timeAgo(t.subtract(const Duration(days: 1)), t), 'hace 1 día');
      expect(timeAgo(t.subtract(const Duration(days: 3)), t), 'hace 3 días');
    });

    testWidgets('el Dashboard avisa "Sin conexión" y que los riegos programados continúan', (tester) async {
      await StatusCache().save(status, DateTime.now().subtract(const Duration(minutes: 5)));
      await irrigation.restoreFromCache();
      device.connected = false;

      await tester.pumpWidget(ChangeNotifierProvider<IrrigationProvider>.value(
        value: irrigation,
        child: MaterialApp(theme: AppTheme.darkTheme, home: const Scaffold(body: OfflineBanner())),
      ));

      expect(find.text('Sin conexión con el programador'), findsOneWidget);
      expect(find.textContaining('Último estado hace 5 min'), findsOneWidget);
      expect(find.textContaining('siguen ejecutándose con el reloj del programador'), findsOneWidget);
    });

    testWidgets('con conexión el aviso no aparece', (tester) async {
      device.connected = true;
      await tester.pumpWidget(ChangeNotifierProvider<IrrigationProvider>.value(
        value: irrigation,
        child: MaterialApp(theme: AppTheme.darkTheme, home: const Scaffold(body: OfflineBanner())),
      ));

      expect(find.text('Sin conexión con el programador'), findsNothing);
    });
  });
}
