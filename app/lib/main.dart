import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:provider/provider.dart';
import 'theme/app_theme.dart';
import 'providers/access_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/backup_provider.dart';
import 'providers/preferences_provider.dart';
import 'providers/device_provider.dart';
import 'providers/forecast_provider.dart';
import 'providers/history_provider.dart';
import 'providers/irrigation_provider.dart';
import 'providers/notification_provider.dart';
import 'providers/schedule_provider.dart';
import 'providers/schedule_syncer.dart';
import 'providers/scheduler_service.dart';
import 'providers/smart_irrigation_provider.dart';
import 'providers/zone_provider.dart';
import 'video_splash.dart';

/// Avisos que llegan con la app en segundo plano o cerrada. Android muestra
/// la notificación por sí mismo; aquí solo se inicializa Firebase.
@pragma('vm:entry-point')
Future<void> _onBackgroundMessage(RemoteMessage message) async {
  await Firebase.initializeApp();
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(_onBackgroundMessage);

  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  runApp(const AquaControlApp());
}

class AquaControlApp extends StatefulWidget {
  const AquaControlApp({super.key});

  @override
  State<AquaControlApp> createState() => _AquaControlAppState();
}

class _AquaControlAppState extends State<AquaControlApp>
    with WidgetsBindingObserver {
  final _deviceProvider     = DeviceProvider();
  final _irrigationProvider = IrrigationProvider();
  final _scheduleProvider   = ScheduleProvider();
  final _scheduler          = SchedulerService();
  final _smartProvider      = SmartIrrigationProvider();
  final _prefsProvider      = PreferencesProvider();
  late final _accessProvider = AccessProvider(
    rotateKey: _deviceProvider.rotateToken,
    onControlChanged: _deviceProvider.setControlUid,
  );
  late final _backupProvider = BackupProvider(
    schedules: _scheduleProvider,
    preferences: _prefsProvider,
    pushSmart: (zone, enabled, threshold) =>
        _deviceProvider.setSmart(zone: zone, enabled: enabled, threshold: threshold),
  );
  late final _syncer = ScheduleSyncer(
    _deviceProvider,
    _scheduleProvider,
    canSync: () => !_accessProvider.isGuest,
  );
  final _messengerKey       = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Conectar IrrigationProvider con DeviceProvider para que envíe HTTP
    _irrigationProvider.setDeviceProvider(_deviceProvider);
    _smartProvider.setDeviceProvider(_deviceProvider);

    // Cuando ScheduleProvider termine de cargar, arrancar scheduler
    // y empujar las programaciones al ESP32
    _scheduleProvider.addListener(_onSchedulesReady);
    _syncer.start();
    // Al dejar de ser invitado, las programaciones propias vuelven a sincronizarse
    _accessProvider.addListener(_syncer.sync);
    _irrigationProvider.restoreFromCache();

    // Avisos con la app abierta: Android no los muestra solo, así que
    // se presentan como un mensaje en pantalla.
    FirebaseMessaging.onMessage.listen((message) {
      final n = message.notification;
      if (n == null) return;
      final messenger = _messengerKey.currentState;
      if (messenger == null) return;
      final isFailure =
          const ['fail', 'sensor', 'rainsensor'].contains(message.data['type']);
      // los colores salen del tema que está en pantalla (claro u oscuro)
      final colors = messenger.context.colors;
      messenger.showSnackBar(SnackBar(
        backgroundColor: isFailure ? colors.danger : colors.bgCardLight,
        content: Text('${n.title ?? 'AquaControl'}\n${n.body ?? ''}',
            style: TextStyle(color: isFailure ? colors.onPrimary : colors.textPrimary)),
      ));
    });
  }

  void _onSchedulesReady() {
    if (!_scheduleProvider.loading) {
      _scheduleProvider.removeListener(_onSchedulesReady);
      _scheduler.init(_irrigationProvider, _scheduleProvider);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      // Al volver al primer plano, verificar conexión con el ESP
      _deviceProvider.checkConnection();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scheduler.dispose();
    _accessProvider.removeListener(_syncer.sync);
    _syncer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider.value(value: _deviceProvider),
        ChangeNotifierProvider.value(value: _irrigationProvider),
        ChangeNotifierProvider.value(value: _scheduleProvider),
        ChangeNotifierProvider(create: (_) => ZoneProvider()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider(create: (_) => HistoryProvider()),
        ChangeNotifierProvider.value(value: _prefsProvider),
        ChangeNotifierProvider.value(value: _accessProvider),
        ChangeNotifierProvider.value(value: _backupProvider),
        ChangeNotifierProvider(create: (_) => ForecastProvider()..load()),
        ChangeNotifierProvider.value(value: _smartProvider),
      ],
      child: Consumer<PreferencesProvider>(
        builder: (context, prefs, _) => MaterialApp(
          title: 'AquaControl',
          scaffoldMessengerKey: _messengerKey,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: prefs.themeMode,
          home: VideoSplash(),
          debugShowCheckedModeBanner: false,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.noScaling),
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppTheme.overlay(context.colors),
              child: child!,
            ),
          ),
        ),
      ),
    );
  }
}
