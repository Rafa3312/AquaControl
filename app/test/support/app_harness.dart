import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:irrigation_app/models/schedule.dart';
import 'package:irrigation_app/providers/access_provider.dart';
import 'package:irrigation_app/providers/auth_provider.dart';
import 'package:irrigation_app/providers/device_provider.dart';
import 'package:irrigation_app/providers/forecast_provider.dart';
import 'package:irrigation_app/providers/history_provider.dart';
import 'package:irrigation_app/providers/irrigation_provider.dart';
import 'package:irrigation_app/providers/notification_provider.dart';
import 'package:irrigation_app/providers/preferences_provider.dart';
import 'package:irrigation_app/providers/schedule_provider.dart';
import 'package:irrigation_app/providers/smart_irrigation_provider.dart';
import 'package:irrigation_app/providers/zone_provider.dart';
import 'package:irrigation_app/screens/main_screen.dart';
import 'package:irrigation_app/services/push_messaging.dart';
import 'package:irrigation_app/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'fake_device.dart';

class FakeAuth extends ChangeNotifier implements AuthProvider {
  @override
  String? get userName => 'Rafa';
  @override
  String? get userEmail => 'rafa@ejemplo.com';
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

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

/// La app completa (MainScreen) con todos sus providers sin Firebase ni equipo.
class AppHarness {
  final device = FakeDevice();
  final firestore = FakeFirebaseFirestore();
  final _session = StreamController<String?>.broadcast();
  late final irrigation = IrrigationProvider()..setDeviceProvider(device);
  late final schedules = ScheduleProvider();
  late final preferences = PreferencesProvider();

  Schedule schedule(String id, int zone, int hour, int minute, int duration) => Schedule(
        id: id,
        name: 'Riego $zone',
        days: const [0, 1, 2, 3, 4, 5, 6],
        startHour: hour,
        startMinute: minute,
        durationMinutes: duration,
        zone: zone,
        isActive: true,
      );

  Widget app({ThemeData? theme, Widget? home}) {
    final uid = _session.stream;
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(create: (_) => FakeAuth()),
        ChangeNotifierProvider<DeviceProvider>.value(value: device),
        ChangeNotifierProvider.value(value: irrigation),
        ChangeNotifierProvider.value(value: schedules),
        ChangeNotifierProvider.value(value: preferences),
        ChangeNotifierProvider(create: (_) => ZoneProvider(firestore: firestore, uidChanges: uid)),
        ChangeNotifierProvider(
            create: (_) => NotificationProvider(
                firestore: firestore, uidChanges: uid, messaging: _NoPush(), supported: true)),
        ChangeNotifierProvider(create: (_) => SmartIrrigationProvider(firestore: firestore, uidChanges: uid)),
        ChangeNotifierProvider(create: (_) => HistoryProvider(firestore: firestore, uidChanges: uid)),
        ChangeNotifierProvider(
            create: (_) => AccessProvider(firestore: firestore, userChanges: const Stream.empty())),
        ChangeNotifierProvider(create: (_) => ForecastProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme ?? AppTheme.lightTheme,
        home: home ?? const MainScreen(),
      ),
    );
  }

  void signIn() => _session.add('u1');

  bool _irrigationClosed = false;

  /// Cierra los temporizadores; se llama dentro de la prueba (antes de que el
  /// marco de pruebas revise que no quede ninguno pendiente).
  void stopTimers() {
    if (_irrigationClosed) return;
    _irrigationClosed = true;
    irrigation.dispose();
  }

  Future<void> dispose() async {
    stopTimers();
    await _session.close();
  }
}
