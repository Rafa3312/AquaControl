import 'package:flutter_test/flutter_test.dart';
import 'package:irrigation_app/models/zone.dart';
import 'package:irrigation_app/providers/irrigation_provider.dart';
import '../support/fake_device.dart';

/// Correcciones de la prueba en el teléfono: al cerrar y abrir la app el
/// contador de un riego en curso volvía a 00:00, y al acabar el riego el
/// contador seguía corriendo hasta el siguiente sondeo.
void main() {
  late IrrigationProvider irrigation;
  late FakeDevice device;

  setUp(() {
    irrigation = IrrigationProvider();
    device = FakeDevice();
    irrigation.setDeviceProvider(device);
  });

  tearDown(() => irrigation.dispose());

  Map<String, dynamic> estado({bool abierta = true, int? elapsed, int? remaining}) => {
        'zones': [
          {
            'id': 1,
            'valve': abierta,
            'manual': false,
            if (elapsed != null) 'elapsed': elapsed,
            if (remaining != null) 'remaining': remaining,
          },
        ],
      };

  group('contador de un riego que la app no inició', () {
    test('al reabrir la app cuenta desde que empezó, no desde cero', () async {
      // Arrange: el programador lleva 200 s regando
      device.status = estado(elapsed: 200, remaining: 100);

      // Act
      await irrigation.syncStatus();

      // Assert
      final desde = DateTime.now().difference(irrigation.zone(1).startTime!).inSeconds;
      expect(irrigation.zone(1).isActive, isTrue);
      expect(desde, inInclusiveRange(199, 202));
      expect(irrigation.zone(1).elapsedTime, startsWith('03:2'));
    });

    test('con firmware anterior (sin "elapsed") cuenta desde que lo notó', () async {
      device.status = estado();

      await irrigation.syncStatus();

      expect(irrigation.zone(1).isActive, isTrue);
      expect(irrigation.zone(1).elapsedTime, '00:00');
    });

    test('si el contador de la app se desvió, se corrige con el del programador', () async {
      await irrigation.turnOn(zone: 1); // la app cree que empezó ahora
      device.status = estado(elapsed: 100);

      await irrigation.syncStatus();

      final desde = DateTime.now().difference(irrigation.zone(1).startTime!).inSeconds;
      expect(desde, inInclusiveRange(99, 102));
    });

    test('una diferencia pequeña (menos de 3 s) no mueve el contador', () async {
      await irrigation.turnOn(zone: 1);
      final antes = irrigation.zone(1).startTime;
      device.status = estado(elapsed: 1);

      await irrigation.syncStatus();

      expect(irrigation.zone(1).startTime, antes);
    });
  });

  group('al cumplirse el riego', () {
    test('se consulta de nuevo sin esperar al siguiente sondeo', () async {
      // Arrange: al programador le falta 0 s; a la nueva consulta ya cerró
      device.status = estado(elapsed: 299, remaining: 0);
      await irrigation.syncStatus();
      expect(irrigation.zone(1).isActive, isTrue);
      device.status = estado(abierta: false);

      // Act: pasa 1 s (remaining + 1)
      await Future<void>.delayed(const Duration(milliseconds: 1300));

      // Assert: el contador ya no corre
      expect(irrigation.zone(1).isActive, isFalse);
      expect(irrigation.zone(1).startTime, isNull);
    });

    test('si el programador cerró antes, se cancela la consulta pendiente', () async {
      device.status = estado(elapsed: 10, remaining: 1);
      await irrigation.syncStatus();
      device.status = estado(abierta: false);
      await irrigation.syncStatus();

      await Future<void>.delayed(const Duration(milliseconds: 1500));

      expect(irrigation.zone(1).isActive, isFalse);
    });
  });

  group('cuenta regresiva', () {
    test('un riego con hora de fin muestra lo que falta, también al reabrir la app', () async {
      device.status = estado(elapsed: 100, remaining: 200);

      await irrigation.syncStatus();

      final z = irrigation.zone(1);
      expect(z.remainingTime, anyOf('03:20', '03:19'));
      expect(z.progress, closeTo(100 / 300, 0.02));
    });

    test('con más de una hora usa horas:minutos:segundos', () async {
      device.status = estado(elapsed: 0, remaining: 3900);

      await irrigation.syncStatus();

      expect(irrigation.zone(1).remainingTime, anyOf('1:05:00', '1:04:59'));
    });

    test('un riego manual sin duración no tiene cuenta regresiva', () async {
      device.status = estado(elapsed: 30);

      await irrigation.syncStatus();

      expect(irrigation.zone(1).remainingTime, isNull);
      expect(irrigation.zone(1).progress, isNull);
    });

    test('la prueba corta empieza la cuenta regresiva en su duración', () async {
      await irrigation.turnOnTest(seconds: 30, zone: 1);

      expect(irrigation.zone(1).remainingTime, anyOf('00:30', '00:29'));
    });

    test('los redondeos de 2 s o menos no mueven la cuenta', () async {
      device.status = estado(elapsed: 100, remaining: 200);
      await irrigation.syncStatus();
      final antes = irrigation.zone(1).endsAt;

      device.status = estado(elapsed: 101, remaining: 199);
      await irrigation.syncStatus();
      expect(irrigation.zone(1).endsAt, antes);

      device.status = estado(elapsed: 110, remaining: 150); // cambió de verdad
      await irrigation.syncStatus();
      expect(irrigation.zone(1).endsAt, isNot(antes));
    });

    test('al terminar el riego se borra la cuenta y nunca baja de cero', () async {
      device.status = estado(elapsed: 10, remaining: 30);
      await irrigation.syncStatus();
      irrigation.zone(1).endsAt = DateTime.now().subtract(const Duration(seconds: 5));
      expect(irrigation.zone(1).remainingTime, '00:00');

      device.status = estado(abierta: false);
      await irrigation.syncStatus();

      expect(irrigation.zone(1).endsAt, isNull);
      expect(irrigation.zone(1).remainingTime, isNull);
    });
  });

  group('ZoneStatus', () {
    test('lee "elapsed" y "remaining" y descarta valores inválidos', () {
      final zonas = ZoneStatus.listFromStatus({
        'zones': [
          {'id': 1, 'valve': true, 'elapsed': 42, 'remaining': 18},
          {'id': 2, 'valve': true, 'elapsed': -5, 'remaining': '9'},
        ],
      });

      expect(zonas[0].elapsedSeconds, 42);
      expect(zonas[0].remainingSeconds, 18);
      expect(zonas[1].elapsedSeconds, isNull);
      expect(zonas[1].remainingSeconds, isNull);
    });
  });
}
