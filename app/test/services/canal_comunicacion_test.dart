import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:irrigation_app/models/zone.dart';
import 'package:irrigation_app/providers/irrigation_provider.dart';
import 'package:irrigation_app/services/canal/canal_comunicacion.dart';
import 'package:irrigation_app/services/canal/comunicacion_simulada.dart';
import 'package:irrigation_app/services/canal/comunicacion_wifi_local.dart';
import '../support/fake_device.dart';

/// Patrón Strategy: las dos formas de hablar con el programador cumplen el
/// mismo contrato, así que el gestor puede usar cualquiera sin cambiar.
void main() {
  var now = DateTime(2026, 12, 8, 3, 43); // martes 3:43

  setUp(() => now = DateTime(2026, 12, 8, 3, 43));

  ComunicacionSimulada simulador() => ComunicacionSimulada(reloj: () => now);

  /// ESP32 falso por HTTP: reutiliza la lógica del simulador como "firmware".
  ComunicacionWifiLocal wifi({List<http.Request>? peticiones}) {
    final equipo = simulador();
    return ComunicacionWifiLocal(
      ip: () => '192.168.1.50',
      token: () => 'token-de-prueba',
      client: MockClient((req) async {
        peticiones?.add(req);
        final Map<String, dynamic>? respuesta;
        if (req.url.path == '/status') {
          respuesta = await equipo.consultarEstado();
        } else if (req.url.path == '/history') {
          respuesta = await equipo.consultarHistorial();
        } else {
          final comando = Comando.values.firstWhere((c) => c.ruta == req.url.path);
          respuesta = await equipo.enviarComando(comando, jsonDecode(req.body) as Map<String, dynamic>);
        }
        return http.Response(jsonEncode(respuesta), 200);
      }),
    );
  }

  bool abierta(Map<String, dynamic> estado, int zona) =>
      ZoneStatus.listFromStatus(estado).firstWhere((z) => z.id == zona).valveOpen;

  // ── El mismo contrato para las dos estrategias ───────────────────────────
  final estrategias = <String, CanalComunicacion Function()>{
    'Wi-Fi local': wifi,
    'Simulador': simulador,
  };

  for (final entrada in estrategias.entries) {
    group('contrato · ${entrada.key}', () {
      late CanalComunicacion canal;
      setUp(() => canal = entrada.value());

      test('consultarEstado devuelve las zonas apagadas', () async {
        final estado = await canal.consultarEstado();
        expect(canal.nombre, entrada.key);
        expect(canal.disponible, isTrue);
        expect(abierta(estado!, 1), isFalse);
        expect(abierta(estado, 2), isFalse);
      });

      test('consultarHistorial responde con la lista de riegos (vacía si no ha regado)', () async {
        final historial = await canal.consultarHistorial();
        expect(historial!['ok'], isTrue);
        expect(historial['records'], isEmpty);
      });

      test('una prueba de 10 s enciende solo esa zona y se apaga sola a los 10 s', () async {
        final r = await canal.enviarComando(Comando.encender, {'zone': 2, 'duration': 1, 'seconds': 10});
        expect(r!['ok'], isTrue);

        now = now.add(const Duration(seconds: 9));
        var estado = await canal.consultarEstado();
        expect(abierta(estado!, 2), isTrue);
        expect(abierta(estado, 1), isFalse);

        now = now.add(const Duration(seconds: 1));
        estado = await canal.consultarEstado();
        expect(abierta(estado!, 2), isFalse);
      });

      test('apagar cierra la zona', () async {
        await canal.enviarComando(Comando.encender, {'zone': 1, 'duration': 0});
        await canal.enviarComando(Comando.apagar, {'zone': 1});
        expect(abierta((await canal.consultarEstado())!, 1), isFalse);
      });

      test('una programación de las 3:45 enciende a las 3:45, no antes', () async {
        await canal.enviarComando(Comando.programaciones, {
          'schedules': [
            {'id': 'p1', 'active': true, 'days': 127, 'startHour': 3, 'startMinute': 45, 'duration': 5, 'zone': 1},
          ],
        });

        now = DateTime(2026, 12, 8, 3, 44, 59);
        expect(abierta((await canal.consultarEstado())!, 1), isFalse);
        now = DateTime(2026, 12, 8, 3, 45);
        expect(abierta((await canal.consultarEstado())!, 1), isTrue);
        now = DateTime(2026, 12, 8, 3, 50);
        expect(abierta((await canal.consultarEstado())!, 1), isFalse);
      });

      test('rechaza una zona o una duración inválidas', () async {
        expect((await canal.enviarComando(Comando.encender, {'zone': 9}))!['ok'], isFalse);
        expect((await canal.enviarComando(Comando.encender, {'zone': 1, 'duration': 500}))!['ok'], isFalse);
        expect((await canal.enviarComando(Comando.riegoInteligente, {'zone': 1, 'threshold': 5}))!['ok'], isFalse);
      });
    });
  }

  group('programador simulado', () {
    test('apagar sin zona apaga todas; encender dos veces no reinicia', () async {
      final canal = simulador();
      await canal.enviarComando(Comando.encender, {'zone': 1, 'duration': 5});
      await canal.enviarComando(Comando.encender, {'zone': 2, 'duration': 5});
      expect((await canal.enviarComando(Comando.encender, {'zone': 1}))!['ok'], isFalse);

      await canal.enviarComando(Comando.apagar);

      final estado = (await canal.consultarEstado())!;
      expect(estado['valve'], isFalse);
      expect((await canal.enviarComando(Comando.apagar, {'zone': 7}))!['ok'], isFalse);
    });

    test('informa que no tiene sensores y la hora de apagado', () async {
      final canal = simulador();
      await canal.enviarComando(Comando.encender, {'zone': 1, 'duration': 10});
      final estado = (await canal.consultarEstado())!;
      final zona = ZoneStatus.listFromStatus(estado).first;

      expect(estado['firmware'], 'sim');
      expect(estado['rain']['valid'], isFalse);
      expect(zona.moisture?.valid ?? false, isFalse);
      expect(zona.stopAt, '03:53');
      expect(estado['rtc'], '2026-12-08T03:43:00');
    });

    test('guarda el riego inteligente y administra las programaciones', () async {
      final canal = simulador();
      expect((await canal.enviarComando(Comando.riegoInteligente, {'zone': 2, 'enabled': true, 'threshold': 55}))!['ok'], isTrue);
      await canal.enviarComando(Comando.programaciones, {
        'schedules': [
          {'id': 'a', 'active': false, 'days': 127, 'startHour': 3, 'startMinute': 43, 'duration': 1, 'zone': 1},
        ],
      });
      expect((await canal.consultarEstado())!['valve'], isFalse, reason: 'inactiva');

      await canal.enviarComando(Comando.activarProgramacion, {'id': 'a', 'active': true});
      expect((await canal.consultarEstado())!['valve'], isTrue);
      await canal.enviarComando(Comando.apagar);
      expect((await canal.consultarEstado())!['valve'], isFalse, reason: 'no se repite el mismo día');

      await canal.enviarComando(Comando.borrarProgramacion, {'id': 'a'});
      expect((await canal.consultarEstado())!['schedules'], 0);
      expect((await canal.enviarComando(Comando.programaciones, {'schedules': 'x'}))!['ok'], isFalse);
      for (final c in [Comando.ponerEnHora, Comando.cambiarClave, Comando.desvincular]) {
        expect((await canal.enviarComando(c))!['ok'], isTrue);
      }
    });

    test('respeta el día de la semana', () async {
      final canal = simulador();
      await canal.enviarComando(Comando.programaciones, {
        'schedules': [
          {'id': 'lunes', 'active': true, 'days': 1, 'startHour': 3, 'startMinute': 43, 'duration': 5, 'zone': 1},
        ],
      });
      expect((await canal.consultarEstado())!['valve'], isFalse); // hoy es martes
    });
  });

  group('Wi-Fi local', () {
    test('manda el token Bearer a la ruta de cada orden', () async {
      final peticiones = <http.Request>[];
      final canal = wifi(peticiones: peticiones);

      await canal.consultarEstado();
      await canal.enviarComando(Comando.encender, {'zone': 1, 'duration': 1});

      expect(peticiones.map((p) => '${p.method} ${p.url}'),
          ['GET http://192.168.1.50/status', 'POST http://192.168.1.50/on']);
      expect(peticiones.every((p) => p.headers['Authorization'] == 'Bearer token-de-prueba'), isTrue);
    });

    test('sin dirección o sin token no envía nada', () async {
      var llamadas = 0;
      final canal = ComunicacionWifiLocal(
        ip: () => null,
        token: () => 't',
        client: MockClient((_) async {
          llamadas++;
          return http.Response('{}', 200);
        }),
      );
      expect(canal.disponible, isFalse);
      expect(await canal.consultarEstado(), isNull);
      expect(await canal.enviarComando(Comando.apagar), isNull);
      expect(llamadas, 0);
    });

    test('avisa el código de respuesta y la pérdida de conexión', () async {
      final codigos = <int>[];
      var perdidas = 0;
      ComunicacionWifiLocal con(Future<http.Response> Function() responder) => ComunicacionWifiLocal(
            ip: () => 'x',
            token: () => 't',
            alResponder: codigos.add,
            alPerderConexion: () => perdidas++,
            timeout: const Duration(milliseconds: 30),
            client: MockClient((_) => responder()),
          );

      expect(await con(() async => http.Response('{"error":"x"}', 401)).consultarEstado(), {'error': 'x'});
      expect(await con(() async => throw const SocketException('sin red')).consultarEstado(), isNull);
      expect(await con(() async => http.Response('no es json', 200)).consultarEstado(), isNull);
      expect(await con(() async => http.Response('[1]', 200)).consultarEstado(), isNull);
      expect(
          await con(() => Future.delayed(const Duration(milliseconds: 200), () => http.Response('{}', 200)))
              .consultarEstado(),
          isNull);

      expect(codigos, [401, 200, 200]);
      expect(perdidas, 1);
    });
  });

  group('el gestor de riego funciona igual con la app en modo simulador', () {
    test('encender y apagar desde IrrigationProvider usando la estrategia simulada', () async {
      final device = _DeviceConCanal(simulador());
      final riego = IrrigationProvider()..setClock(() => now);
      riego.setDeviceProvider(device);

      await riego.turnOn(zone: 1);
      await riego.syncStatus();
      expect(riego.zone(1).isActive, isTrue);

      await riego.turnOff(zone: 1);
      now = now.add(const Duration(seconds: 7));
      await riego.syncStatus();
      expect(riego.zone(1).isActive, isFalse);
      riego.dispose();
    });
  });
}

/// Contexto mínimo del patrón: delega en la estrategia que reciba.
class _DeviceConCanal extends FakeDevice {
  final CanalComunicacion elegido;
  _DeviceConCanal(this.elegido);

  @override
  Future<Map<String, dynamic>?> getStatus() => elegido.consultarEstado();

  @override
  Future<bool> turnOn({int zone = 1, int durationMinutes = 0, int durationSeconds = 0}) async {
    final r = await elegido.enviarComando(Comando.encender, {'zone': zone, 'duration': durationMinutes});
    return r?['ok'] == true;
  }

  @override
  Future<bool> turnOff({int? zone}) async {
    final r = await elegido.enviarComando(Comando.apagar, {'zone': zone});
    return r?['ok'] == true;
  }
}
