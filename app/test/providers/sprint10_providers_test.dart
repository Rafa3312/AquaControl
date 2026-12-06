import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irrigation_app/l10n/app_strings.dart';
import 'package:irrigation_app/models/backup.dart';
import 'package:irrigation_app/models/schedule.dart';
import 'package:irrigation_app/models/units.dart';
import 'package:irrigation_app/providers/access_provider.dart';
import 'package:irrigation_app/providers/backup_provider.dart';
import 'package:irrigation_app/providers/preferences_provider.dart';
import 'package:irrigation_app/providers/schedule_provider.dart';
import 'package:irrigation_app/services/account_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 40));

Schedule sched(String id, int zone, {bool active = true}) => Schedule(
      id: id,
      name: 'Riego $id',
      days: const [0, 2, 4],
      startHour: 6,
      startMinute: 0,
      durationMinutes: 10,
      zone: zone,
      isActive: active,
    );

/// Sprint 10: preferencias (HU-15), acceso compartido (HU-17), respaldo (HU-19)
/// y "Mis datos" (HU-15).
void main() {
  group('preferencias', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('arranca en español y en litros', () async {
      final prefs = PreferencesProvider();
      await settle();

      expect(prefs.language, AppLanguage.es);
      expect(prefs.units, VolumeUnit.liters);
      expect(prefs.loaded, isTrue);
      expect(prefs.tr('nav.reports'), 'Reportes');
      expect(prefs.volume(12.44), '12.4 L');
    });

    test('cambia a inglés y galones y lo recuerda al volver a abrir la app', () async {
      final prefs = PreferencesProvider();
      await settle();

      await prefs.setLanguage(AppLanguage.en);
      await prefs.setUnits(VolumeUnit.gallons);
      final reopened = PreferencesProvider();
      await settle();

      expect(reopened.language, AppLanguage.en);
      expect(reopened.units, VolumeUnit.gallons);
      expect(reopened.tr('nav.reports'), 'Reports');
      expect(reopened.volume(378.5411784), '100 gal');
    });

    test('elegir lo mismo no avisa dos veces', () async {
      final prefs = PreferencesProvider();
      await settle();
      var n = 0;
      prefs.addListener(() => n++);

      await prefs.setLanguage(AppLanguage.es);
      await prefs.setUnits(VolumeUnit.liters);

      expect(n, 0);
    });

    test('aplica las preferencias de un respaldo e ignora valores desconocidos', () async {
      final prefs = PreferencesProvider();
      await settle();

      await prefs.applyMap({'language': 'en', 'units': 'galones'});
      expect(prefs.language, AppLanguage.en);
      expect(prefs.units, VolumeUnit.liters);

      await prefs.applyMap(null);
      expect(prefs.toMap(), {'language': 'en', 'units': 'liters'});
    });

    test('valores guardados dañados vuelven a los predeterminados', () async {
      SharedPreferences.setMockInitialValues({'pref_language': 'xx', 'pref_units': '??'});
      final prefs = PreferencesProvider();
      await settle();
      expect(prefs.language, AppLanguage.es);
      expect(prefs.units, VolumeUnit.liters);
    });
  });

  group('respaldo y restauración', () {
    late FakeFirebaseFirestore firestore;
    late StreamController<String?> session;
    late ScheduleProvider schedules;
    late PreferencesProvider prefs;
    late BackupProvider backups;
    final pushed = <String>[];

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      pushed.clear();
      firestore = FakeFirebaseFirestore();
      session = StreamController<String?>.broadcast();
      schedules = ScheduleProvider();
      prefs = PreferencesProvider();
      await settle();
      backups = BackupProvider(
        schedules: schedules,
        preferences: prefs,
        firestore: firestore,
        uidChanges: session.stream,
        pushSmart: (zone, enabled, threshold) async {
          pushed.add('$zone:$enabled:$threshold');
          return true;
        },
      );
      await firestore.doc('users/u1/zones/1').set({'name': 'Jardín', 'smartEnabled': true, 'threshold': 55, 'flowLpm': 7.2});
      await firestore.doc('users/u1/zones/2').set({'name': 'Huerto', 'flowLpm': 6.8});
      await schedules.addSchedule(sched('a', 1));
      await schedules.addSchedule(sched('b', 2));
      session.add('u1');
      await settle();
    });

    tearDown(() async {
      backups.dispose();
      await session.close();
    });

    test('sin sesión no se puede respaldar ni restaurar', () async {
      session.add(null);
      await settle();
      expect(await backups.create(), 'No hay sesión activa');
      expect(await backups.restore(const AquaBackup()), 'No hay sesión activa');
    });

    test('respalda programaciones, zonas y preferencias', () async {
      await prefs.setUnits(VolumeUnit.gallons);

      expect(await backups.create(), isNull);
      await settle();

      final b = backups.last!;
      expect(b.version, 2);
      expect(b.schedules.map((s) => s.id).toSet(), {'a', 'b'});
      expect(b.zones.map((z) => z.name), ['Jardín', 'Huerto']);
      expect(b.zones.first.threshold, 55);
      expect(b.zones.last.flowLpm, 6.8);
      expect(b.preferences['units'], 'gallons');
      expect(b.createdAt, isNotNull);
    });

    test('se guardan solo los últimos 5 respaldos', () async {
      for (var i = 0; i < 7; i++) {
        expect(await backups.create(), isNull);
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await settle();

      expect((await firestore.collection('users/u1/backups').get()).size, 5);
      expect(backups.backups.length, 5);
    });

    test('al restaurar pide el plan, reemplaza lo de las zonas cubiertas y reenvía el riego inteligente', () async {
      expect(await backups.create(), isNull);
      await settle();
      final saved = backups.last!;

      // Después del respaldo el usuario cambió cosas
      await firestore.doc('users/u1/zones/1').set({'name': 'Cambiado', 'threshold': 80}, SetOptions(merge: true));
      await schedules.addSchedule(sched('nueva', 1));
      await prefs.setUnits(VolumeUnit.liters);
      await prefs.setLanguage(AppLanguage.en);

      final plan = backups.plan(saved);
      expect(plan.schedulesReplaced, 3); // a, b y la que se agregó después
      expect(plan.schedulesKept, 0);
      expect(plan.zonesReplaced, 2);

      expect(await backups.restore(saved), isNull);

      final z1 = (await firestore.doc('users/u1/zones/1').get()).data()!;
      expect(z1['name'], 'Jardín');
      expect(z1['threshold'], 55);
      expect(schedules.schedules.map((s) => s.id).toSet(), {'a', 'b'});
      expect(prefs.language, AppLanguage.es);
      expect(pushed, contains('1:true:55'));
    });

    test('un respaldo anterior a la Zona 2 restaura sin borrar las programaciones de la Zona 2', () async {
      final old = AquaBackup(version: 1, schedules: [sched('viejo', 1)]);

      expect(await backups.restore(old), isNull);

      expect(schedules.schedules.map((s) => s.id).toSet(), {'viejo', 'b'});
      // y no toca las zonas ni manda riego inteligente
      expect((await firestore.doc('users/u1/zones/2').get()).data()!['name'], 'Huerto');
      expect(pushed, isEmpty);
    });

    test('si el respaldo trae dos programaciones activas de una zona solo queda una', () async {
      final backup = AquaBackup(
        schedules: [sched('x', 1), sched('y', 1)],
        zones: const [BackupZone(1), BackupZone(2)],
      );

      await backups.restore(backup);

      expect(schedules.schedules.where((s) => s.zone == 1 && s.isActive).length, 1);
    });

    test('los valores inválidos del respaldo no se escriben en las zonas', () async {
      final backup = AquaBackup.tryParse('x', {
        'schemaVersion': 2,
        'zones': [
          {'id': 1, 'threshold': 5, 'flowLpm': 99, 'name': 'Bueno'},
        ],
      })!;

      await backups.restore(backup);

      final z1 = (await firestore.doc('users/u1/zones/1').get()).data()!;
      expect(z1['name'], 'Bueno');
      expect(z1['threshold'], 55, reason: 'el umbral inválido (5%) se descartó');
      expect(z1['flowLpm'], 7.2, reason: 'el caudal inválido (99 L/min) se descartó');
    });
  });

  group('acceso compartido', () {
    late FakeFirebaseFirestore firestore;
    late StreamController<AccessUser?> users;
    late AccessProvider access;
    var rotateResult = true;
    var rotations = 0;
    final controlChanges = <String?>[];

    const alicia = AccessUser('alicia', email: 'alicia@ejemplo.com', emailVerified: true, displayName: 'Alicia');

    AccessProvider build() => AccessProvider(
          firestore: firestore,
          userChanges: users.stream,
          rotateKey: () async {
            rotations++;
            return rotateResult;
          },
          onControlChanged: (owner) async => controlChanges.add(owner),
        );

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      firestore = FakeFirebaseFirestore();
      users = StreamController<AccessUser?>.broadcast();
      rotateResult = true;
      rotations = 0;
      controlChanges.clear();
      access = build();
    });

    tearDown(() async {
      access.dispose();
      await users.close();
    });

    test('valida el correo, a uno mismo, duplicados y el límite de personas', () async {
      users.add(alicia);
      await settle();

      expect(await access.invite('no-es-correo'), 'invalid');
      expect(await access.invite('  ALICIA@ejemplo.com '), 'self');
      expect(await access.invite('beto@ejemplo.com'), isNull);
      await settle();
      expect(await access.invite('BETO@ejemplo.com'), 'duplicate');
      for (var i = 0; i < AccessProvider.maxGuests - 1; i++) {
        expect(await access.invite('p$i@ejemplo.com'), isNull);
        await settle();
      }
      expect(await access.invite('otro@ejemplo.com'), 'limit');
    });

    test('sin sesión no se puede invitar ni revocar', () async {
      users.add(null);
      await settle();
      expect(await access.invite('beto@ejemplo.com'), 'session');
      expect(await access.revoke('beto@ejemplo.com'), 'session');
    });

    test('la invitación queda pendiente, en minúsculas y solo con permiso de control', () async {
      users.add(alicia);
      await settle();

      await access.invite('Beto@Ejemplo.com');
      await settle();

      final doc = (await firestore.doc('users/alicia/shares/beto@ejemplo.com').get()).data()!;
      expect(doc['status'], 'pending');
      expect(doc['role'], 'control');
      expect(doc['ownerName'], 'Alicia');
      expect(access.guests.single.email, 'beto@ejemplo.com');
      expect(access.guests.single.status, ShareStatus.pending);
    });

    test('revocar borra el acceso y cambia la clave local del programador', () async {
      users.add(alicia);
      await settle();
      await access.invite('beto@ejemplo.com');
      await settle();

      expect(await access.revoke('beto@ejemplo.com'), isNull);
      await settle();

      expect((await firestore.doc('users/alicia/shares/beto@ejemplo.com').get()).exists, isFalse);
      expect(rotations, 1);
      expect(access.needsRotation, isFalse);
      expect(access.guests, isEmpty);
    });

    test('si el programador no estaba en línea, el acceso se quita pero queda pendiente cambiar la clave', () async {
      users.add(alicia);
      await settle();
      await access.invite('beto@ejemplo.com');
      await settle();
      rotateResult = false;

      expect(await access.revoke('beto@ejemplo.com'), 'rotate');
      expect(access.needsRotation, isTrue);

      // Más tarde, con el programador en la red Wi-Fi
      rotateResult = true;
      expect(await access.rotateKey(), isTrue);
      expect(access.needsRotation, isFalse);
    });

    test('el invitado ve sus invitaciones solo con el correo verificado', () async {
      await firestore.doc('users/alicia/shares/beto@ejemplo.com').set({
        'email': 'beto@ejemplo.com',
        'status': 'pending',
        'role': 'control',
        'ownerName': 'Alicia',
      });
      users.add(const AccessUser('beto', email: 'beto@ejemplo.com', emailVerified: false));
      await settle();
      expect(access.invitations, isEmpty);
      expect(access.emailVerified, isFalse);

      users.add(const AccessUser('beto', email: 'Beto@Ejemplo.com', emailVerified: true));
      await settle();

      expect(access.invitations.single.ownerUid, 'alicia');
      expect(access.invitations.single.ownerName, 'Alicia');
    });

    test('aceptar exige el correo verificado; con él pasa a controlar el programador del dueño', () async {
      await firestore.doc('users/alicia/shares/beto@ejemplo.com').set({
        'email': 'beto@ejemplo.com',
        'status': 'pending',
        'role': 'control',
        'ownerName': 'Alicia',
      });
      users.add(const AccessUser('beto', email: 'beto@ejemplo.com', emailVerified: false));
      await settle();
      const invite = ShareInvite(
          ownerUid: 'alicia', ownerName: 'Alicia', email: 'beto@ejemplo.com', status: ShareStatus.pending);
      expect(await access.accept(invite), 'verify');
      expect(controlChanges, isEmpty);

      users.add(const AccessUser('beto', email: 'beto@ejemplo.com', emailVerified: true));
      await settle();
      expect(await access.accept(invite), isNull);

      final saved = (await firestore.doc('users/alicia/shares/beto@ejemplo.com').get()).data()!;
      expect(saved['status'], 'active');
      expect(saved['guestUid'], 'beto');
      expect(access.isGuest, isTrue);
      expect(access.controlOwnerUid, 'alicia');
      expect(access.controlOwnerName, 'Alicia');
      expect(controlChanges, ['alicia']);
    });

    test('el invitado recuerda a quién controla al reabrir la app y puede dejar de usarlo', () async {
      await firestore.doc('users/alicia/shares/beto@ejemplo.com').set({
        'email': 'beto@ejemplo.com',
        'status': 'pending',
        'role': 'control',
        'ownerName': 'Alicia',
      });
      const beto = AccessUser('beto', email: 'beto@ejemplo.com', emailVerified: true);
      users.add(beto);
      await settle();
      await access.accept(const ShareInvite(
          ownerUid: 'alicia', ownerName: 'Alicia', email: 'beto@ejemplo.com', status: ShareStatus.pending));
      access.dispose();

      // La app se vuelve a abrir
      controlChanges.clear();
      access = build();
      users.add(beto);
      await settle();
      expect(access.controlOwnerUid, 'alicia');
      expect(controlChanges, ['alicia']);

      await access.leave();
      expect(access.isGuest, isFalse);
      expect(controlChanges.last, isNull);
      expect((await firestore.doc('users/alicia/shares/beto@ejemplo.com').get()).exists, isFalse);
    });

    test('las invitaciones mal formadas se ignoran', () {
      expect(ShareInvite.tryParse('alicia', {'status': 'pending'}), isNull);
      expect(ShareInvite.tryParse('alicia', {'email': ''}), isNull);
      expect(ShareInvite.tryParse('alicia', {'email': 'a@b.co', 'status': 'active'})!.status, ShareStatus.active);
      expect(ShareInvite.tryParse('alicia', {'email': 'a@b.co'})!.status, ShareStatus.pending);
    });

    test('validateEmail acepta correos normales y rechaza texto suelto', () {
      expect(AccessProvider.validateEmail('beto@ejemplo.com'), isNull);
      expect(AccessProvider.validateEmail(' beto@ejemplo.com '), isNull);
      expect(AccessProvider.validateEmail('beto@'), isNotNull);
      expect(AccessProvider.validateEmail('beto@ejemplo'), isNotNull);
      expect(AccessProvider.validateEmail('be to@ejemplo.com'), isNotNull);
      expect(AccessProvider.validateEmail(''), isNotNull);
    });

    test('manda el correo de verificación y refresca el usuario; si falla lo dice', () async {
      var sent = 0;
      var refreshed = 0;
      final ok = AccessProvider(
        firestore: firestore,
        userChanges: users.stream,
        sendVerification: () async => sent++,
        refreshUser: () async => refreshed++,
      );
      expect(await ok.sendVerificationEmail(), isTrue);
      await ok.refreshVerification();
      expect([sent, refreshed], [1, 1]);
      ok.dispose();

      final broken = AccessProvider(
        firestore: firestore,
        userChanges: users.stream,
        sendVerification: () async => throw Exception('sin red'),
        refreshUser: () async => throw Exception('sin red'),
      );
      expect(await broken.sendVerificationEmail(), isFalse);
      await broken.refreshVerification(); // no lanza
      broken.dispose();
    });

    test('al cerrar sesión se limpia todo', () async {
      users.add(alicia);
      await settle();
      await access.invite('beto@ejemplo.com');
      await settle();
      expect(access.guests, isNotEmpty);

      users.add(null);
      await settle();

      expect(access.guests, isEmpty);
      expect(access.signedIn, isFalse);
    });
  });

  group('Mis datos', () {
    late FakeFirebaseFirestore firestore;

    setUp(() async {
      firestore = FakeFirebaseFirestore();
      await firestore.doc('users/u1').set({'notificationsEnabled': true});
      await firestore.doc('users/u1/zones/1').set({'name': 'Jardín'});
      await firestore.doc('users/u1/zones/2').set({'name': 'Huerto'});
      for (var i = 0; i < 3; i++) {
        await firestore.doc('users/u1/notifications/n$i').set({'type': 'start'});
      }
      for (var i = 0; i < 450; i++) {
        await firestore.doc('users/u1/history/h$i').set({'zone': 1});
      }
      await firestore.doc('users/u1/dailyStats/2026-11-02').set({'date': '2026-11-02'});
      await firestore.doc('users/u1/backups/b1').set({'schemaVersion': 2});
      await firestore.doc('users/u1/shares/beto@ejemplo.com').set({'email': 'beto@ejemplo.com'});
      await firestore.doc('users/u1/fcmTokens/t1').set({'platform': 'android'});
      await firestore.doc('users/u1/alertState/fail_1').set({'lastAtMs': 1});
      await firestore.doc('devices/u1').set({'token': 'x' * 36});
      await firestore.doc('deviceStatus/u1').set({'offline': false});
      await firestore.doc('users/otro/zones/1').set({'name': 'No tocar'});
    });

    test('si una colección no se puede consultar la marca como desconocida y no se queda esperando', () async {
      final roto = _FirestoreSinPermiso(firestore);
      final summary = await AccountService(firestore: roto).summary('u1');

      expect(summary.zones, 2);
      expect(summary.backups, AccountSummary.unknown);
      expect(summary.sharedAccess, AccountSummary.unknown);
    });

    test('resume lo que se guarda de la cuenta', () async {
      final summary = await AccountService(firestore: firestore).summary('u1');

      expect(summary.zones, 2);
      expect(summary.notifications, 3);
      expect(summary.historyRecords, 450);
      expect(summary.dailySummaries, 1);
      expect(summary.backups, 1);
      expect(summary.sharedAccess, 1);
    });

    test('corrige el nombre y valida que no esté vacío ni sea muy largo', () async {
      String? saved;
      final service = AccountService(firestore: firestore, updateName: (n) async => saved = n);

      expect(await service.updateName('  María  '), isNull);
      expect(saved, 'María');
      expect(await service.updateName('   '), 'Escribe tu nombre');
      expect(await service.updateName('x' * 61), 'Máximo 60 caracteres');
      expect(AccountService.validateName('x' * 60), isNull);
    });

    test('si no se puede guardar el nombre avisa', () async {
      final service = AccountService(firestore: firestore, updateName: (_) async => throw Exception('sin red'));
      expect(await service.updateName('María'), contains('No se pudo guardar'));
    });

    test('eliminar la cuenta borra todos sus datos (también más de 400 registros) y no toca otras cuentas', () async {
      var authDeleted = false;
      final service = AccountService(firestore: firestore, deleteAuthUser: () async => authDeleted = true);

      expect(await service.deleteAll('u1'), isNull);

      for (final name in AccountService.collections) {
        expect((await firestore.collection('users/u1/$name').get()).size, 0, reason: name);
      }
      expect((await firestore.doc('users/u1').get()).exists, isFalse);
      expect((await firestore.doc('devices/u1').get()).exists, isFalse);
      expect((await firestore.doc('deviceStatus/u1').get()).exists, isFalse);
      expect(authDeleted, isTrue);
      expect((await firestore.doc('users/otro/zones/1').get()).exists, isTrue);
    });

    test('si Firebase pide volver a iniciar sesión lo indica', () async {
      final service = AccountService(
        firestore: firestore,
        deleteAuthUser: () async => throw Exception('[firebase_auth/requires-recent-login] reciente'),
      );
      expect(await service.deleteAll('u1'), 'reauth');
    });

    test('otro error al borrar la cuenta de acceso se reporta como fallo', () async {
      final service = AccountService(firestore: firestore, deleteAuthUser: () async => throw Exception('red'));
      expect(await service.deleteAll('u1'), 'failed');
    });
  });
}

/// Firestore al que le niegan el permiso en algunas colecciones, como pasa si
/// las reglas de la nube todavía no se publicaron.
class _FirestoreSinPermiso extends Fake implements FirebaseFirestore {
  final FirebaseFirestore base;
  _FirestoreSinPermiso(this.base);

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    if (path.endsWith('/backups') || path.endsWith('/shares')) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
    }
    return base.collection(path);
  }
}
