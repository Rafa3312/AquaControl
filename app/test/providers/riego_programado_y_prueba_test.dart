import 'package:flutter_test/flutter_test.dart';
import 'package:irrigation_app/models/schedule.dart';
import 'package:irrigation_app/providers/irrigation_provider.dart';
import 'package:irrigation_app/providers/schedule_provider.dart';
import 'package:irrigation_app/providers/schedule_syncer.dart';
import 'package:irrigation_app/utils/device_clock.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../support/fake_device.dart';

/// Correcciones: (1) la prueba de riego de 10 s no se apagaba y (2) un riego
/// programado a las 3:45 no llegaba al programador.
void main() {
  group('prueba de riego corta', () {
    late IrrigationProvider irrigation;
    late FakeDevice device;
    var now = DateTime(2026, 11, 20, 3, 43);

    setUp(() {
      now = DateTime(2026, 11, 20, 3, 43);
      irrigation = IrrigationProvider()..setClock(() => now);
      device = FakeDevice();
      irrigation.setDeviceProvider(device);
    });

    tearDown(() => irrigation.dispose());

    test('manda los segundos exactos al ESP32 y, al cumplirse, lo APAGA', () async {
      // Arrange / Act: prueba de 1 s (la de 10 s usa la misma ruta)
      await irrigation.turnOnTest(seconds: 1, zone: 1);
      expect(irrigation.zone(1).isActive, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 1300));

      // Assert: se mandó 1 min (firmware viejo) y 1 s (firmware v3.6) y se apagó en el ESP32
      expect(device.commands, ['on:1:1:s1', 'off:1']);
      expect(irrigation.zone(1).isActive, isFalse);
    });

    test('el sondeo no vuelve a marcar activa la zona que acaba de apagarse', () async {
      // Arrange: la prueba termina, pero el ESP32 todavía reporta la válvula abierta
      await irrigation.turnOnTest(seconds: 1, zone: 1);
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      device.status = {
        'zones': [
          {'id': 1, 'valve': true, 'manual': true},
        ],
      };

      // Act
      await irrigation.syncStatus();

      // Assert: antes la zona reaparecía activa con el contador en 0
      expect(irrigation.zone(1).isActive, isFalse);
      expect(irrigation.zone(1).elapsedTime, '00:00');
    });

    test('pasada la ventana de gracia, si el ESP32 sigue abierto se refleja la realidad', () async {
      await irrigation.turnOnTest(seconds: 1, zone: 1);
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      device.status = {
        'zones': [
          {'id': 1, 'valve': true, 'manual': true},
        ],
      };

      now = now.add(const Duration(seconds: 7)); // el /off nunca llegó
      await irrigation.syncStatus();

      expect(irrigation.zone(1).isActive, isTrue);
    });

    test('apagar a mano tampoco deja que el sondeo reviva la zona', () async {
      await irrigation.turnOn(zone: 2);
      await irrigation.turnOff(zone: 2);
      device.status = {
        'zones': [
          {'id': 2, 'valve': true, 'manual': true},
        ],
      };

      await irrigation.syncStatus();

      expect(irrigation.zone(2).isActive, isFalse);
    });

    test('un ESP32 que no encendió deja la zona en error y sin timer pendiente', () async {
      device.commandsOk = false;

      await irrigation.turnOnTest(seconds: 1, zone: 1);
      await Future<void>.delayed(const Duration(milliseconds: 1300));

      expect(device.commands, ['on:1:1:s1']); // nunca se mandó /off
      expect(irrigation.zone(1).status, IrrigationStatus.error);
    });
  });

  group('reloj del programador', () {
    late IrrigationProvider irrigation;
    late FakeDevice device;
    final now = DateTime(2026, 11, 20, 3, 43, 0);

    setUp(() {
      irrigation = IrrigationProvider()..setClock(() => now);
      device = FakeDevice();
      irrigation.setDeviceProvider(device);
    });

    tearDown(() => irrigation.dispose());

    test('si el ESP32 va 2 minutos atrasado, la app lo pone en hora', () async {
      // Arrange: el teléfono marca 3:43 y el programador 3:41
      device.status = {'rtc': '2026-11-20T03:41:00', 'zones': []};

      await irrigation.syncStatus();

      expect(device.clockSyncs, [now]);
    });

    test('con diferencia menor o igual a 5 s no se toca el reloj', () async {
      device.status = {'rtc': '2026-11-20T03:43:05', 'zones': []};
      await irrigation.syncStatus();
      device.status = {'rtc': '2026-11-20T03:42:55', 'zones': []};
      await irrigation.syncStatus();

      expect(device.clockSyncs, isEmpty);
    });

    test('un ESP32 11 s atrasado (riego 4:18 que empezaba 4:18:11) se corrige', () async {
      device.status = {'rtc': '2026-11-20T03:42:49', 'zones': []};

      await irrigation.syncStatus();

      expect(device.clockSyncs, [now]);
    });

    test('con 6 s de diferencia sí, pero solo un intento por minuto', () async {
      device.status = {'rtc': '2026-11-20T03:43:06', 'zones': []};

      await irrigation.syncStatus();
      await irrigation.syncStatus();

      expect(device.clockSyncs.length, 1);
    });

    test('sin "rtc" en /status (firmware viejo) no hace nada', () async {
      device.status = {'zones': []};
      await irrigation.syncStatus();
      expect(device.clockSyncs, isEmpty);
    });
  });

  group('DeviceClock', () {
    test('lee la hora del programador y rechaza formatos inválidos', () {
      expect(DeviceClock.parse('2026-11-20T03:41:09'), DateTime(2026, 11, 20, 3, 41, 9));
      expect(DeviceClock.parse(null), isNull);
      expect(DeviceClock.parse(42), isNull);
      expect(DeviceClock.parse('20/11/2026 03:41'), isNull);
      expect(DeviceClock.parse('2026-13-20T03:41:09'), isNull);
      expect(DeviceClock.parse('2026-11-20T24:00:00'), isNull);
      expect(DeviceClock.parse('2026-11-20T03:60:00'), isNull);
    });

    test('mide el desfase con signo y decide cuándo corregir (límite de 5 s)', () {
      final phone = DateTime(2026, 11, 20, 3, 43, 0);
      expect(DeviceClock.driftSeconds(DateTime(2026, 11, 20, 3, 41, 0), phone), -120);
      expect(DeviceClock.driftSeconds(DateTime(2026, 11, 20, 3, 43, 30), phone), 30);
      expect(DeviceClock.needsSync('2026-11-20T03:43:05', phone), isFalse);
      expect(DeviceClock.needsSync('2026-11-20T03:43:06', phone), isTrue);
      expect(DeviceClock.needsSync('2026-11-20T03:42:54', phone), isTrue);
      expect(DeviceClock.needsSync('basura', phone), isFalse);
    });

    test('da formato AAAA-MM-DDTHH:MM:SS con ceros', () {
      expect(DeviceClock.format(DateTime(2026, 1, 5, 3, 4, 9)), '2026-01-05T03:04:09');
    });
  });

  group('envío de programaciones al ESP32', () {
    late ScheduleProvider schedules;
    late FakeDevice device;
    late ScheduleSyncer syncer;

    Schedule at3_45() => Schedule(
          id: 's1',
          name: 'Prueba',
          days: const [0, 1, 2, 3, 4, 5, 6],
          startHour: 3,
          startMinute: 45,
          durationMinutes: 5,
          zone: 1,
          isActive: true,
        );

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      schedules = ScheduleProvider();
      await settle();
      device = FakeDevice();
      syncer = ScheduleSyncer(device, schedules, retryDelay: const Duration(milliseconds: 50));
    });

    tearDown(() => syncer.dispose());

    test('una programación creada con el ESP32 conectado se envía con su hora', () async {
      syncer.start();
      await settle();
      device.scheduleSyncs.clear();

      await schedules.addSchedule(at3_45());
      await settle();

      expect(device.scheduleSyncs.length, 1);
      final sent = device.scheduleSyncs.single.single;
      expect(sent['startHour'], 3);
      expect(sent['startMinute'], 45);
      expect(sent['days'], 127);
      expect(sent['active'], isTrue);
      expect(syncer.pending, isFalse);
    });

    test('si la app estaba desconectada, el cambio NO se pierde: se envía al reconectar', () async {
      // Arrange: sin conexión cuando se crea la programación (el bug original)
      device.connected = false;
      syncer.start();
      await schedules.addSchedule(at3_45());
      await settle();
      expect(device.scheduleSyncs, isEmpty);
      expect(syncer.pending, isTrue);

      // Act: vuelve la conexión
      device.setConnected(true);
      await settle();

      // Assert
      expect(device.scheduleSyncs.length, 1);
      expect(syncer.pending, isFalse);
    });

    test('si el ESP32 no responde, reintenta hasta lograrlo', () async {
      device.scheduleFailures = 2;
      syncer.start();
      await schedules.addSchedule(at3_45());
      await Future<void>.delayed(const Duration(milliseconds: 300));

      expect(device.scheduleSyncs.length, greaterThanOrEqualTo(3));
      expect(syncer.pending, isFalse);
    });

    test('cuando ya está al día no vuelve a enviar', () async {
      syncer.start();
      await schedules.addSchedule(at3_45());
      await settle();
      final sent = device.scheduleSyncs.length;

      expect(await syncer.sync(), isTrue);

      expect(device.scheduleSyncs.length, sent);
    });

    test('convierte los días a máscara de bits (Lun, Mié, Vie = 21)', () {
      expect(ScheduleSyncer.daysToBitmask([0, 2, 4]), 21);
      expect(ScheduleSyncer.daysToBitmask([]), 0);
      expect(ScheduleSyncer.daysToBitmask([0, 1, 2, 3, 4, 5, 6]), 127);
    });

    test('start() dos veces no duplica los escuchas', () async {
      syncer.start();
      syncer.start();
      await settle();
      device.scheduleSyncs.clear();

      await schedules.addSchedule(at3_45());
      await settle();

      expect(device.scheduleSyncs.length, 1);
    });
  });
}
