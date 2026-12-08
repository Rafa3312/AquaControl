import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irrigation_app/l10n/app_strings.dart';
import 'package:irrigation_app/models/backup.dart';
import 'package:irrigation_app/models/schedule.dart';
import 'package:irrigation_app/models/units.dart';

/// Sprint 10: unidades (HU-15), catálogo de textos (HU-15) y respaldo (HU-19).
void main() {
  group('unidades de agua', () {
    test('convierte litros a galones y de vuelta (ida y vuelta sin perder precisión)', () {
      for (final liters in [0.0, 1.0, 7.2, 8.0, 12.5, 100.0, 1234.5, 17486.0]) {
        final gal = Units.fromLiters(liters, VolumeUnit.gallons);
        expect(Units.toLiters(gal, VolumeUnit.gallons), closeTo(liters, 1e-9), reason: '$liters L');
      }
      expect(Units.fromLiters(3.785411784, VolumeUnit.gallons), closeTo(1, 1e-12));
      expect(Units.toLiters(1, VolumeUnit.gallons), closeTo(3.785411784, 1e-12));
    });

    test('en litros no cambia nada', () {
      expect(Units.fromLiters(7.2, VolumeUnit.liters), 7.2);
      expect(Units.toLiters(7.2, VolumeUnit.liters), 7.2);
    });

    test('da formato con símbolo y decimales (límite de 100)', () {
      expect(Units.formatVolume(12.44, VolumeUnit.liters), '12.4 L');
      expect(Units.formatVolume(99.94, VolumeUnit.liters), '99.9 L');
      expect(Units.formatVolume(100, VolumeUnit.liters), '100 L');
      expect(Units.formatVolume(378.5411784, VolumeUnit.gallons), '100 gal');
      expect(Units.formatVolume(7.57, VolumeUnit.gallons), '2.0 gal');
      expect(Units.symbol(VolumeUnit.gallons), 'gal');
      expect(Units.flowSymbol(VolumeUnit.liters), 'L/min');
      expect(Units.flowSymbol(VolumeUnit.gallons), 'gal/min');
    });

    test('el caudal escrito en galones se guarda siempre en litros', () {
      // El usuario con galones escribe 1.9 gal/min: se guarda ≈ 7.19 L/min
      final liters = Units.parseFlowInput('1.9', VolumeUnit.gallons)!;
      expect(liters, closeTo(7.19, 0.01));
      expect(Units.formatFlowInput(liters, VolumeUnit.gallons), '1.90');
      expect(Units.parseFlowInput('7,2', VolumeUnit.liters), 7.2);
      expect(Units.parseFlowInput(' 8 ', VolumeUnit.liters), 8);
      expect(Units.parseFlowInput('abc', VolumeUnit.liters), isNull);
      expect(Units.formatFlowInput(8, VolumeUnit.liters), '8');
    });

    test('lee el nombre de la unidad guardada', () {
      expect(Units.parse('gallons'), VolumeUnit.gallons);
      expect(Units.parse('liters'), VolumeUnit.liters);
      expect(Units.parse('galones'), isNull);
      expect(Units.parse(null), isNull);
    });
  });

  group('catálogo de textos en dos idiomas', () {
    test('cada clave existe en español y en inglés', () {
      expect(AppStrings.es.keys.toSet(), AppStrings.en.keys.toSet());
    });

    test('ningún texto está vacío y los marcadores {x} coinciden en los dos idiomas', () {
      final marker = RegExp(r'\{(\w+)\}');
      for (final key in AppStrings.es.keys) {
        expect(AppStrings.es[key], isNotEmpty, reason: key);
        expect(AppStrings.en[key], isNotEmpty, reason: key);
        final es = marker.allMatches(AppStrings.es[key]!).map((m) => m.group(1)).toSet();
        final en = marker.allMatches(AppStrings.en[key]!).map((m) => m.group(1)).toSet();
        expect(en, es, reason: 'marcadores de $key');
      }
    });

    test('traduce y reemplaza los parámetros', () {
      expect(AppStrings.t(AppLanguage.es, 'nav.reports'), 'Reportes');
      expect(AppStrings.t(AppLanguage.en, 'nav.reports'), 'Reports');
      expect(AppStrings.t(AppLanguage.en, 'share.limit', {'max': '5'}), 'You can share with at most 5 people');
      expect(AppStrings.t(AppLanguage.es, 'share.revokeBody', {'email': 'a@b.com'}), contains('a@b.com'));
    });

    test('una clave que no existe se nota en pantalla', () {
      expect(AppStrings.t(AppLanguage.es, 'no.existe'), 'no.existe');
      expect(AppStrings.t(AppLanguage.en, 'no.existe'), 'no.existe');
    });

    test('lee el idioma guardado y da su nombre', () {
      expect(AppStrings.parse('en'), AppLanguage.en);
      expect(AppStrings.parse('es'), AppLanguage.es);
      expect(AppStrings.parse('fr'), isNull);
      expect(AppStrings.languageName(AppLanguage.es), 'Español');
      expect(AppStrings.languageName(AppLanguage.en), 'English');
    });
  });

  group('respaldo', () {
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

    test('guarda y lee un respaldo completo (versión 2)', () {
      final backup = AquaBackup(
        schedules: [sched('a', 1), sched('b', 2)],
        zones: const [
          BackupZone(1, name: 'Jardín', smartEnabled: true, threshold: 55, flowLpm: 7.2),
          BackupZone(2, name: 'Huerto', smartEnabled: false, threshold: 60, flowLpm: 6.8),
        ],
        preferences: const {'language': 'en', 'units': 'gallons'},
      );

      final read = AquaBackup.tryParse('x', backup.toMap())!;

      expect(read.version, 2);
      expect(read.schedules.map((s) => s.id), ['a', 'b']);
      expect(read.zones.map((z) => z.name), ['Jardín', 'Huerto']);
      expect(read.zones.first.flowLpm, 7.2);
      expect(read.preferences['units'], 'gallons');
    });

    test('rechaza versiones desconocidas y descarta zonas y valores inválidos', () {
      expect(AquaBackup.tryParse('x', {'schemaVersion': 0}), isNull);
      expect(AquaBackup.tryParse('x', {'schemaVersion': 3}), isNull);
      expect(AquaBackup.tryParse('x', {'schemaVersion': 'dos'}), isNull);
      expect(AquaBackup.tryParse('x', {}), isNull);

      final read = AquaBackup.tryParse('x', {
        'schemaVersion': 2,
        'zones': [
          {'id': 1, 'name': '', 'threshold': 5, 'flowLpm': 99, 'smartEnabled': 'sí'}, // todo inválido salvo el id
          {'id': 9, 'name': 'No existe'},
          'basura',
        ],
        'schedules': [
          {'id': 'rota'}, // programación dañada: se omite
        ],
      })!;
      expect(read.zones.length, 1);
      expect(read.zones.single.name, isNull);
      expect(read.zones.single.threshold, isNull);
      expect(read.zones.single.flowLpm, isNull);
      expect(read.zones.single.smartEnabled, isNull);
      expect(read.schedules, isEmpty);
    });

    test('lee la fecha de Firestore', () {
      final read = AquaBackup.tryParse('x', {
        'schemaVersion': 2,
        'createdAt': Timestamp.fromDate(DateTime.utc(2026, 11, 4)),
      })!;
      expect(read.createdAt!.toUtc(), DateTime.utc(2026, 11, 4));
    });

    test('un respaldo anterior a la Zona 2 cubre solo la zona 1', () {
      // Versión 1: sin zonas, programaciones sin campo "zone"
      final old = AquaBackup.tryParse('old', {
        'schemaVersion': 1,
        'schedules': [
          {
            'id': 'v1',
            'name': 'Antiguo',
            'days': [0],
            'startHour': 6,
            'startMinute': 0,
            'durationMinutes': 5,
          },
        ],
      })!;

      expect(old.schedules.single.zone, 1);
      expect(old.coveredZones, {1});
    });

    test('restaurar un respaldo anterior a la Zona 2 NO borra las programaciones de la Zona 2', () {
      // Bug del Sprint 10: al restaurar se borraban las de la zona 2
      final old = AquaBackup(version: 1, schedules: [sched('viejo', 1)]);
      final current = [sched('a1', 1), sched('a2', 1, active: false), sched('b1', 2), sched('b2', 2, active: false)];

      final result = old.mergeSchedules(current);

      expect(result.map((s) => s.id), ['viejo', 'b1', 'b2']);
    });

    test('con un respaldo completo se reemplazan las programaciones de las dos zonas', () {
      final backup = AquaBackup(
        schedules: [sched('r1', 1)],
        zones: const [BackupZone(1), BackupZone(2)],
      );
      final current = [sched('a1', 1), sched('b1', 2)];

      expect(backup.mergeSchedules(current).map((s) => s.id), ['r1']);
    });

    test('muestra qué se reemplaza y qué se conserva antes de confirmar', () {
      final old = AquaBackup(version: 1, schedules: [sched('viejo', 1)]);
      final plan = old.plan([sched('a1', 1), sched('a2', 1), sched('b1', 2)]);

      expect(plan.schedulesReplaced, 2);
      expect(plan.schedulesKept, 1);
      expect(plan.zonesReplaced, 0);

      final full = AquaBackup(zones: const [BackupZone(1), BackupZone(2)]).plan([sched('a1', 1)]);
      expect(full.zonesReplaced, 2);
    });

    test('un respaldo vacío de la versión 2 sin zonas ni programaciones no cubre nada', () {
      expect(const AquaBackup().coveredZones, isEmpty);
      expect(const AquaBackup(version: 1).coveredZones, {1});
    });
  });
}
