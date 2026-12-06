import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irrigation_app/models/day_plan.dart';
import 'package:irrigation_app/models/schedule.dart';
import 'package:irrigation_app/providers/preferences_provider.dart';
import 'package:irrigation_app/screens/home/widgets/zone_card.dart';
import 'package:irrigation_app/theme/app_theme.dart';
import 'package:irrigation_app/theme/motion.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../support/app_harness.dart';

/// Diseño "Cristal" con la franja del día: contraste de ambos temas, cálculos de la franja,
/// pantalla principal en claro y oscuro y preferencia de apariencia.
double _lum(Color c) {
  double f(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
}

/// Pinta `top` (con su transparencia) sobre `base`.
Color _over(Color top, Color base) => Color.alphaBlend(top, base);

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
          'zone2': c.zone2,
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
      });

      test('modo ${entry.key}: el texto se lee sobre el cristal, incluso encima de un resplandor', () {
        for (final glow in [null, c.glowA, c.glowB, c.glowC]) {
          final fondo = glow == null ? c.bgPrimary : _over(glow, c.bgPrimary);
          final cristal = _over(c.glass, fondo);
          for (final surface in [fondo, cristal]) {
            expect(_contrast(c.textPrimary, surface), greaterThanOrEqualTo(4.5));
            expect(_contrast(c.textSecondary, surface), greaterThanOrEqualTo(4.5));
            expect(_contrast(c.primary, surface), greaterThanOrEqualTo(4.5));
            expect(_contrast(c.zone2, surface), greaterThanOrEqualTo(4.5));
          }
        }
      });

      test('modo ${entry.key}: el título se lee sobre el verde de una zona regando', () {
        // el degradado es más fuerte abajo; ahí está el detalle de la zona
        final alpha = c.brightness == Brightness.dark ? 107 : 90;
        final verde = _over(c.running.withAlpha(alpha), _over(c.glass, c.bgPrimary));
        expect(_contrast(c.textPrimary, verde), greaterThanOrEqualTo(4.5));
      });
    }

    test('cada zona tiene su color y los temas usan Manrope', () {
      expect(AppColors.light.zone(1), isNot(AppColors.light.zone(2)));
      expect(AppTheme.lightTheme.brightness, Brightness.light);
      expect(AppTheme.darkTheme.brightness, Brightness.dark);
      expect(AppTheme.display(20).fontFamily, 'Manrope');
      expect(AppTheme.lightTheme.textTheme.bodyMedium!.fontFamily, 'Manrope');
      expect(AppColors.light.lerp(AppColors.dark, 1).bgPrimary, AppColors.dark.bgPrimary);
      expect(AppColors.light.lerp(null, 0.5), AppColors.light);
      expect(AppColors.light.copyWith(), AppColors.light);
      expect(AppTheme.overlay(AppColors.light).statusBarIconBrightness, Brightness.dark);
      expect(AppTheme.overlay(AppColors.dark).statusBarIconBrightness, Brightness.light);
    });
  });

  group('botones con icono', () {
    for (final entry in {'claro': AppTheme.lightTheme, 'oscuro': AppTheme.darkTheme}.entries) {
      testWidgets('en modo ${entry.key} el icono se ve: no tiene el color del fondo del botón', (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: entry.value,
          home: Scaffold(
            body: Center(
              child: ElevatedButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.add_rounded),
                label: const Text('Crear'),
              ),
            ),
          ),
        ));

        final c = entry.value.extension<AppColors>()!;
        final iconColor = IconTheme.of(tester.element(find.byIcon(Icons.add_rounded))).color!;
        expect(iconColor, c.onPrimary);
        expect(_contrast(iconColor, c.primary), greaterThanOrEqualTo(4.5));
      });
    }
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
    /// Una pestaña de la barra de abajo (el mismo texto también está en pantalla).
    Finder tab(String label) => find.descendant(of: find.byType(GlassNavBar), matching: find.text(label));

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
      expect(find.text('Regando 00:00'), findsOneWidget);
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

      await tester.tap(tab('Programas'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('la píldora de la barra se desliza hasta la pestaña elegida', (tester) async {
      await open(tester, AppTheme.darkTheme, size: const Size(360, 780));
      double pillLeft() => tester.getTopLeft(find.byKey(const ValueKey('nav-pill'))).dx;

      final inicio = pillLeft();
      await tester.tap(tab('Reportes'));
      await tester.pump(); // arranca la animación
      await tester.pump(const Duration(milliseconds: 60));
      final enCamino = pillLeft();
      await tester.pumpAndSettle();
      final final_ = pillLeft();

      expect(enCamino, greaterThan(inicio), reason: 'ya se mueve');
      expect(enCamino, lessThan(final_), reason: 'aún no llega: se desliza, no salta');
      expect(final_ - inicio, closeTo(3 * (360 - 32 - 12) / 4, 1));
      await close(tester);
    });

    testWidgets('al cambiar de pestaña la nueva entra y la anterior se desvanece, sin perder su estado',
        (tester) async {
      await open(tester, AppTheme.lightTheme, size: const Size(360, 780));
      await tester.tap(tab('Zonas'));
      await tester.pump(const Duration(milliseconds: 60));
      final entrando = tester.widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity)).toList();
      expect(entrando.where((o) => o.opacity == 1), isNotEmpty);
      await tester.pumpAndSettle();

      // volver a Inicio: sigue ahí con sus zonas
      await tester.tap(tab('Inicio'));
      await tester.pumpAndSettle();
      expect(find.byType(ZoneCard), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('sin animaciones del sistema la píldora salta directo', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await tester.pumpWidget(app.app(theme: AppTheme.lightTheme));
      app.signIn();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();

      await tester.tap(tab('Reportes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      final left = tester.getTopLeft(find.byKey(const ValueKey('nav-pill'))).dx;
      expect(left, greaterThan(200));
      await close(tester);
    });

    testWidgets('una zona regando se tiñe de verde de abajo hacia arriba', (tester) async {
      await open(tester, AppTheme.darkTheme);
      double relleno() => tester
          .widget<AnimatedOpacity>(find.byKey(const ValueKey('zone-running-fill')).first)
          .opacity;
      expect(relleno(), 0);

      await tester.tap(find.byKey(const ValueKey('zone-toggle-1')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(relleno(), 1);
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
