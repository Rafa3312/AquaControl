import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irrigation_app/l10n/app_strings.dart';
import 'package:irrigation_app/models/schedule.dart';
import 'package:irrigation_app/providers/access_provider.dart';
import 'package:irrigation_app/providers/backup_provider.dart';
import 'package:irrigation_app/providers/preferences_provider.dart';
import 'package:irrigation_app/providers/schedule_provider.dart';
import 'package:irrigation_app/screens/settings/backup_screen.dart';
import 'package:irrigation_app/screens/settings/share_access_screen.dart';
import 'package:irrigation_app/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pantallas de Compartir acceso y Respaldo (Sprint 10).
void main() {
  late FakeFirebaseFirestore firestore;
  late PreferencesProvider prefs;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pumpAndSettle();
  }

  // Espera las operaciones asíncronas y dibuja un cuadro SIN avanzar 4 s (el
  // SnackBar desaparecería antes de poder verlo)
  Future<void> frame(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    firestore = FakeFirebaseFirestore();
    prefs = PreferencesProvider();
  });

  group('Compartir acceso', () {
    late StreamController<AccessUser?> users;
    late AccessProvider access;
    var rotated = 0;
    var verificationsSent = 0;
    var refreshes = 0;

    Future<void> open(WidgetTester tester, AccessUser? user) async {
      await tester.binding.setSurfaceSize(const Size(400, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      users = StreamController<AccessUser?>.broadcast();
      rotated = 0;
      verificationsSent = 0;
      refreshes = 0;
      access = AccessProvider(
        firestore: firestore,
        userChanges: users.stream,
        sendVerification: () async => verificationsSent++,
        refreshUser: () async => refreshes++,
        rotateKey: () async {
          rotated++;
          return true;
        },
      );
      addTearDown(() async {
        access.dispose();
        await users.close();
      });
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
          ChangeNotifierProvider<AccessProvider>.value(value: access),
        ],
        child: MaterialApp(theme: AppTheme.darkTheme, home: const ShareAccessScreen()),
      ));
      users.add(user);
      await settle(tester);
    }

    const alicia = AccessUser('alicia', email: 'alicia@ejemplo.com', emailVerified: true, displayName: 'Alicia');

    testWidgets('sin correo escrito no se puede invitar; al invitar avisa a quién se envió', (tester) async {
      await open(tester, alicia);
      ElevatedButton boton() => tester.widget<ElevatedButton>(find.ancestor(
          of: find.text('Invitar'), matching: find.byWidgetPredicate((w) => w is ElevatedButton)));

      expect(boton().onPressed, isNull, reason: 'campo vacío');
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      expect(boton().onPressed, isNull, reason: 'solo espacios');

      await tester.enterText(find.byType(TextField), 'beto@ejemplo.com');
      await tester.pump();
      expect(boton().onPressed, isNotNull);
      await tester.tap(find.text('Invitar'));
      await frame(tester);

      expect(find.text('Invitación enviada a beto@ejemplo.com'), findsOneWidget);
      expect(boton().onPressed, isNull, reason: 'el campo se vació');
    });

    testWidgets('invita por correo, lo muestra como pendiente y lo revoca con confirmación', (tester) async {
      await open(tester, alicia);
      expect(find.text('Aún no has invitado a nadie.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'beto@ejemplo.com');
      await tester.pump();
      await tester.tap(find.text('Invitar'));
      await settle(tester);

      expect(find.text('beto@ejemplo.com'), findsOneWidget);
      expect(find.text('Invitación pendiente'), findsOneWidget);

      await tester.tap(find.text('Revocar'));
      await tester.pumpAndSettle();
      expect(find.text('Revocar acceso'), findsOneWidget);
      expect(find.textContaining('beto@ejemplo.com'), findsWidgets);
      await tester.tap(find.text('Revocar').last);
      await settle(tester);

      expect(find.text('Aún no has invitado a nadie.'), findsOneWidget);
      expect(rotated, 1, reason: 'al revocar se cambia la clave local del programador');
    });

    testWidgets('un correo inválido o el propio muestran el error', (tester) async {
      await open(tester, alicia);

      await tester.enterText(find.byType(TextField), 'no-es-correo');
      await tester.pump();
      await tester.tap(find.text('Invitar'));
      await frame(tester);
      expect(find.text('Escribe un correo válido'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'alicia@ejemplo.com');
      await tester.pump();
      await tester.tap(find.text('Invitar'));
      await frame(tester);
      expect(find.text('No puedes invitarte a ti mismo'), findsOneWidget);
    });

    testWidgets('revocar cancelando no quita el acceso', (tester) async {
      await firestore.doc('users/alicia/shares/beto@ejemplo.com').set({
        'email': 'beto@ejemplo.com', 'status': 'active', 'role': 'control', 'ownerName': 'Alicia',
      });
      await open(tester, alicia);
      expect(find.text('Con acceso'), findsOneWidget);

      await tester.tap(find.text('Revocar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await settle(tester);

      expect(find.text('beto@ejemplo.com'), findsOneWidget);
      expect(rotated, 0);
    });

    testWidgets('el invitado ve la invitación y la acepta; luego ve que controla el programador del dueño', (tester) async {
      await firestore.doc('users/alicia/shares/beto@ejemplo.com').set({
        'email': 'beto@ejemplo.com', 'status': 'pending', 'role': 'control', 'ownerName': 'Alicia',
      });
      await open(tester, const AccessUser('beto', email: 'beto@ejemplo.com', emailVerified: true));
      expect(find.text('Alicia te invitó a controlar su programador'), findsOneWidget);

      await tester.tap(find.text('Aceptar'));
      await settle(tester);

      expect(find.text('Controlas el programador de Alicia'), findsOneWidget);
      expect(find.text('Dejar de usar'), findsOneWidget);
    });

    testWidgets('con el correo sin verificar pide verificarlo y manda el correo', (tester) async {
      await open(tester, const AccessUser('beto', email: 'beto@ejemplo.com', emailVerified: false));
      expect(find.textContaining('Verifica tu correo para compartir'), findsOneWidget);

      await tester.tap(find.text('Enviar correo de verificación'));
      await frame(tester);
      expect(verificationsSent, 1);
      expect(find.text('Correo enviado. Ábrelo y toca el enlace.'), findsOneWidget);

      await tester.tap(find.text('Ya lo verifiqué'));
      await frame(tester);
      expect(refreshes, 1);
    });

    testWidgets('con el correo verificado no aparece el aviso de verificación', (tester) async {
      await open(tester, alicia);
      expect(find.textContaining('Verifica tu correo para compartir'), findsNothing);
    });

    testWidgets('con el correo sin verificar no se ven invitaciones', (tester) async {
      await firestore.doc('users/alicia/shares/beto@ejemplo.com').set({
        'email': 'beto@ejemplo.com', 'status': 'pending', 'role': 'control', 'ownerName': 'Alicia',
      });
      await open(tester, const AccessUser('beto', email: 'beto@ejemplo.com', emailVerified: false));
      expect(find.text('INVITACIONES PARA TI'), findsNothing);
    });

    testWidgets('en inglés los textos cambian de idioma', (tester) async {
      await open(tester, alicia);
      await tester.runAsync(() => prefs.setLanguage(AppLanguage.en));
      await tester.pump();

      expect(find.text('Invite'), findsOneWidget);
      expect(find.text("Person's email"), findsOneWidget);
      expect(find.text('You have not invited anyone yet.'), findsOneWidget);
    });
  });

  group('Respaldo y restauración', () {
    late StreamController<String?> session;
    late ScheduleProvider schedules;
    late BackupProvider backups;

    Schedule sched(String id, int zone) => Schedule(
          id: id,
          name: 'Riego $id',
          days: const [0],
          startHour: 6,
          startMinute: 0,
          durationMinutes: 10,
          zone: zone,
          isActive: true,
        );

    Future<void> open(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      session = StreamController<String?>.broadcast();
      schedules = ScheduleProvider();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      backups = BackupProvider(
        schedules: schedules,
        preferences: prefs,
        firestore: firestore,
        uidChanges: session.stream,
      );
      addTearDown(() async {
        backups.dispose();
        await session.close();
      });
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
          ChangeNotifierProvider<BackupProvider>.value(value: backups),
        ],
        child: MaterialApp(theme: AppTheme.darkTheme, home: const BackupScreen()),
      ));
      session.add('u1');
      await settle(tester);
    }

    testWidgets('sin respaldos lo dice; "Respaldar ahora" guarda uno', (tester) async {
      await open(tester);
      expect(find.text('Aún no hay respaldos'), findsOneWidget);

      await tester.runAsync(() => schedules.addSchedule(sched('a', 1)));
      await tester.tap(find.text('Respaldar ahora'));
      await frame(tester);

      expect(find.text('Respaldo guardado'), findsOneWidget);
      expect(find.text('Aún no hay respaldos'), findsNothing);
      expect(find.text('Restaurar'), findsOneWidget);
    });

    testWidgets('restaurar muestra qué se reemplaza y pide confirmación', (tester) async {
      await open(tester);
      await tester.runAsync(() async {
        await schedules.addSchedule(sched('a', 1));
        await schedules.addSchedule(sched('b', 2));
      });
      await tester.tap(find.text('Respaldar ahora'));
      await settle(tester);
      await tester.runAsync(() => schedules.addSchedule(sched('c', 1))); // cambio posterior

      await tester.tap(find.text('Restaurar'));
      await tester.pumpAndSettle();

      expect(find.text('Restaurar respaldo'), findsOneWidget);
      expect(find.text('Se reemplazará:'), findsOneWidget);
      expect(find.textContaining('3 programaciones'), findsWidgets);
      expect(find.textContaining('2 zonas'), findsWidgets);

      // Cancelar no cambia nada
      await tester.tap(find.text('Cancelar'));
      await settle(tester);
      expect(schedules.schedules.length, 3);

      // Confirmar restaura (se limpia el aviso anterior para ver el nuevo)
      ScaffoldMessenger.of(tester.element(find.byType(BackupScreen))).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restaurar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restaurar').last);
      await frame(tester);
      expect(find.text('Respaldo restaurado'), findsOneWidget);
      expect(schedules.schedules.map((s) => s.id).toSet(), {'a', 'b'});
    });
  });
}
