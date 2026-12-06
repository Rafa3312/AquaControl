import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irrigation_app/models/day_plan.dart';
import 'package:irrigation_app/models/schedule.dart';
import 'package:irrigation_app/providers/preferences_provider.dart';
import 'package:irrigation_app/screens/home/widgets/zone_card.dart';
import 'package:irrigation_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../support/app_harness.dart';

/// Diseño "La franja del día": contraste de ambos temas, cálculos de la franja,
/// pantalla principal en claro y oscuro y preferencia de apariencia.
double _lum(Color c) {
  double f(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
}

double _contrast(Color a, Color b) {
  final l = [_lum(a), _lum(b)]..sort();
  return (l[1] + 0.05) / (l[0] + 0.05);
}

void main() {
  group('accesibilidad de los colores', () {
    for (final entry in {'claro': AppColors.light, 'oscuro': AppColors.dark}.entries) {
      final c = entry.value;
      test('modo ${entry.key}: todo texto tiene contraste de 4.5:1 o más', () {
        final texts = {
          'textPrimary': c.textPrimary,
          'textSecondary': c.textSecondary,
          'textMuted': c.textMuted,
          'primary': c.primary,
          'success': c.success,
          'danger': c.danger,
          'warning': c.warning,
          'soil': c.soil,
        };
        for (final t in texts.entries) {
          expect(_contrast(t.value, c.bgPrimary), greaterThanOrEqualTo(4.5), reason: '${t.key} sobre fondo');
          expect(_contrast(t.value, c.bgCard), greaterThanOrEqualTo(4.5), reason: '${t.key} sobre tarjeta');
        }
        expect(_contrast(c.onPrimary, c.primary), greaterThanOrEqualTo(4.5), reason: 'texto de botón');
        expect(_contrast(c.textPrimary, c.waterFill), greaterThanOrEqualTo(4.5), reason: 'sobre el agua');
        expect(_contrast(c.textSecondary, c.waterFill), greaterThanOrEqualTo(4.5), reason: 'detalle sobre el agua');
      });
    }

    test('cada zona tiene su color y los temas usan las dos tipografías', () {
      expect(AppColors.light.zone(1), isNot(AppColors.light.zone(2)));
      expect(AppTheme.lightTheme.brightness, Brightness.light);
      expect(AppTheme.darkTheme.brightness, Brightness.dark);
      expect(AppTheme.display(20).fontFamily, 'Bricolage');
      expect(AppTheme.lightTheme.textTheme.bodyMedium!.fontFamily, 'Atkinson');
      expect(AppColors.light.lerp(AppColors.dark, 1).bgPrimary, AppColors.dark.bgPrimary);
      expect(AppColors.light.lerp(null, 0.5), AppColors.light);
      expect(AppColors.light.copyWith(), AppColors.light);
      expect(AppTheme.overlay(AppColors.light).statusBarIconBrightness, Brightness.dark);
      expect(AppTheme.overlay(AppColors.dark).statusBarIconBrightness, Brightness.light);
    });
  });

  group('la franja del día', () {
    Schedule s(int zone, int h, int m, {bool active = true, List<int> days = const [0, 1, 2, 3, 4, 5, 6]}) =>
        Schedule(
          id: '$zone-$h-$m',
          name: 'x',
          days: days,
          startHour: h,
          startMinute: m,
          durationMinutes: 10,
          zone: zone,
          isActive: active,
        );
    final martes = DateTime(2026, 12, 8, 13, 20);

    test('toma solo las programaciones activas de hoy, en orden', () {
      final runs = DayPlan.today(
        [s(2, 18, 30), s(1, 6, 0), s(1, 7, 0, active: false), s(2, 5, 0, days: const [0])],
        martes,
      );
      expect(runs.map((r) => r.timeLabel), ['06:00', '18:30']);
      expect(runs.map((r) => r.done), [true, false]);
    });

    test('un riego cuenta como hecho al terminar, no al empezar', () {
      expect(DayPlan.today([s(1, 13, 11)], martes).single.done, isFalse);
      expect(DayPlan.today([s(1, 13, 10)], martes).single.done, isTrue);
    });

    test('próximo riego: hoy, mañana o el día de la semana', () {
      expect(DayPlan.next(s(1, 18, 30), martes), 'Hoy 18:30, 10 min');
      expect(DayPlan.next(s(1, 6, 0), martes), 'Mañana 06:00, 10 min');
      expect(DayPlan.next(s(1, 6, 0, days: const [0]), martes), 'Lun 06:00, 10 min');
      expect(DayPlan.next(s(1, 6, 0, days: const [1]), martes), 'Mar 06:00, 10 min');
      expect(DayPlan.next(s(1, 6, 0, active: false), martes), isNull);
      expect(DayPlan.next(s(1, 6, 0, days: const []), martes), isNull);
      expect(DayPlan.next(null, martes), isNull);
    });

    test('avance de un riego en curso', () {
      final start = DateTime(2026, 12, 8, 6, 0);
      expect(DayPlan.progress(start, '06:10', start.add(const Duration(minutes: 5))), 0.5);
      expect(DayPlan.progress(start, '06:10', start.add(const Duration(minutes: 20))), 1.0);
      expect(DayPlan.progress(DateTime(2026, 12, 8, 23, 55), '00:05', DateTime(2026, 12, 9, 0, 0)), 0.5);
      expect(DayPlan.progress(null, '06:10', start), isNull);
      expect(DayPlan.progress(start, null, start), isNull);
      expect(DayPlan.progress(start, 'xx', start), isNull);
      expect(DayPlan.progress(start, '06:00', start), isNull);
    });
  });

  group('pantalla principal', () {
    late AppHarness app;

    Future<void> open(WidgetTester tester, ThemeData theme, {Size size = const Size(360, 1700)}) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(app.app(theme: theme));
      app.signIn();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      app = AppHarness();
    });

    /// Desmonta la app y detiene el sondeo (si no, quedan temporizadores).
    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      app.stopTimers();
      await tester.pump(const Duration(seconds: 1));
    }

    tearDown(() => app.dispose());

    for (final entry in {'claro': AppTheme.lightTheme, 'oscuro': AppTheme.darkTheme}.entries) {
      testWidgets('en modo ${entry.key} se dibuja en un teléfono angosto sin desbordes', (tester) async {
        await open(tester, entry.value);

        expect(find.text('Mi riego'), findsOneWidget);
        expect(find.text('Programador conectado'), findsOneWidget);
        expect(find.byType(ZoneCard), findsNWidgets(2));
        expect(find.text('Sin regar'), findsNWidgets(2));
        expect(find.text('Hoy no hay riegos programados'), findsOneWidget);
        expect(find.text('Inicio'), findsOneWidget);
        expect(find.text('Reportes'), findsWidgets);
        expect(tester.takeException(), isNull);
        await close(tester);
      });
    }

    testWidgets('el botón redondo enciende y apaga su zona', (tester) async {
      await open(tester, AppTheme.lightTheme);

      await tester.tap(find.byKey(const ValueKey('zone-toggle-2')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(app.device.commands, ['on:2:0']);
      expect(find.textContaining('Regando'), findsOneWidget);
      expect(find.text('Hasta que la detengas'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('zone-toggle-2')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(app.device.commands, ['on:2:0', 'off:2']);
      expect(find.text('Sin regar'), findsNWidgets(2));
      await close(tester);
    });

    testWidgets('un riego programado en curso bloquea el botón', (tester) async {
      await open(tester, AppTheme.lightTheme);
      app.irrigation.activateFromSchedule(1);
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byKey(const ValueKey('zone-toggle-1')));
      await tester.pump(const Duration(milliseconds: 300));

      expect(app.device.commands, isEmpty);
      expect(find.byIcon(Icons.lock_clock_rounded), findsOneWidget);
      await close(tester);
    });

    testWidgets('el menú de la zona lanza la prueba rápida de 10 s', (tester) async {
      await open(tester, AppTheme.darkTheme);

      await tester.tap(find.byTooltip('Opciones de Zona 1'));
      await tester.pumpAndSettle();
      expect(find.text('Prueba rápida'), findsOneWidget);
      expect(find.text('Riego inteligente por humedad'), findsOneWidget);

      await tester.tap(find.text('10 s'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(app.device.commands, ['on:1:1:s10']);
      await tester.pump(const Duration(seconds: 11)); // se apaga sola
      expect(app.device.commands, ['on:1:1:s10', 'off:1']);
      await close(tester);
    });

    testWidgets('la franja muestra los riegos programados de hoy', (tester) async {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await app.schedules.addSchedule(app.schedule('a', 1, 0, 0, 1));
        await app.schedules.addSchedule(app.schedule('b', 2, 23, 59, 1));
      });
      await open(tester, AppTheme.lightTheme);

      expect(find.byTooltip('Zona 1 00:00'), findsOneWidget);
      expect(find.byTooltip('Zona 2 23:59'), findsOneWidget);
      await close(tester);
    });

    testWidgets('con el simulador lo dice arriba', (tester) async {
      app.device.simulated = true;
      await open(tester, AppTheme.lightTheme);

      expect(find.text('Simulador activo'), findsOneWidget);
      expect(find.textContaining('no se está regando de verdad'), findsOneWidget);
      await close(tester);
    });

    testWidgets('las pestañas de la barra flotante cambian de pantalla', (tester) async {
      await open(tester, AppTheme.lightTheme, size: const Size(360, 780));

      await tester.tap(find.text('Programas').last);
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
      await close(tester);
    });
  });

  group('apariencia', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('sigue al teléfono por defecto, se puede fijar y se recuerda', () async {
      final prefs = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(prefs.themeMode, ThemeMode.system);

      await prefs.setThemeMode(ThemeMode.light);
      await prefs.setThemeMode(ThemeMode.light); // sin cambios
      final reopened = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(reopened.themeMode, ThemeMode.light);
      expect(reopened.toMap().containsKey('theme'), isFalse, reason: 'es propia del teléfono');
    });
  });
}
