import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irrigation_app/providers/device_provider.dart';
import 'package:irrigation_app/services/canal/canal_comunicacion.dart';
import 'package:irrigation_app/services/canal/comunicacion_simulada.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sesión cerrada: el contexto del patrón no necesita Firebase para elegir canal.
class _SinSesion extends Fake implements FirebaseAuth {
  @override
  User? get currentUser => null;

  @override
  Stream<User?> authStateChanges() => const Stream.empty();
}

/// Canal espía: anota lo que el contexto le pide.
class _CanalEspia implements CanalComunicacion {
  final String etiqueta;
  final List<String> pedidos = [];
  Map<String, dynamic>? respuesta = {'ok': true, 'valve': true};

  _CanalEspia(this.etiqueta);

  @override
  String get nombre => etiqueta;

  @override
  bool get disponible => true;

  @override
  Future<Map<String, dynamic>?> consultarHistorial() async => {'ok': true, 'records': <Object>[]};

  @override
  Future<Map<String, dynamic>?> consultarEstado() async {
    pedidos.add('estado');
    return respuesta;
  }

  @override
  Future<Map<String, dynamic>?> enviarComando(Comando comando, [Map<String, dynamic> datos = const {}]) async {
    pedidos.add('${comando.name} $datos');
    return respuesta;
  }
}

/// Canal cuyo historial lanza una excepción.
class _CanalQueFalla extends _CanalEspia {
  _CanalQueFalla() : super('falla');

  @override
  Future<Map<String, dynamic>?> consultarHistorial() async => throw Exception('sin red');
}

/// Contexto del patrón Strategy (DeviceProvider): usa solo la interfaz y
/// cambia de estrategia en tiempo de ejecución.
void main() {
  late _CanalEspia wifi;
  late _CanalEspia simulado;

  DeviceProvider build({CanalComunicacion? canalSimulado}) => DeviceProvider(
        auth: _SinSesion(),
        firestore: FakeFirebaseFirestore(),
        canalWifi: wifi,
        canalSimulado: canalSimulado ?? simulado,
      );

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    wifi = _CanalEspia('wifi');
    simulado = _CanalEspia('simulado');
  });

  test('getHistory devuelve los riegos del canal y null si no responde o falla', () async {
    final device = build();
    expect((await device.getHistory())!['records'], isEmpty);

    final fallido = DeviceProvider(
      auth: _SinSesion(),
      firestore: FakeFirebaseFirestore(),
      canalWifi: _CanalQueFalla(),
      canalSimulado: simulado,
    );
    expect(await fallido.getHistory(), isNull);
    device.dispose();
    fallido.dispose();
  });

  test('arranca con el canal Wi-Fi y sin conexión', () async {
    final device = build();
    await settle();

    expect(device.canal, same(wifi));
    expect(device.simulando, isFalse);
    expect(device.isConnected, isFalse);
    device.dispose();
  });

  test('al elegir el simulador cambia de estrategia, queda conectado y lo recuerda', () async {
    final device = build();
    final estados = <bool>[];
    device.addListener(() => estados.add(device.isConnected));

    await device.usarSimulador(true);

    expect(device.canal, same(simulado));
    expect(device.isConnected, isTrue);
    // pasa por desconectado y luego conectado: así se reenvían las programaciones
    expect(estados, [false, true]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('canal_simulador'), isTrue);

    final reabierta = build();
    await settle();
    expect(reabierta.simulando, isTrue);
    device.dispose();
    reabierta.dispose();
  });

  test('volver al Wi-Fi deja de usar el simulador; repetir la misma elección no hace nada', () async {
    final device = build();
    await device.usarSimulador(true);
    var avisos = 0;
    device.addListener(() => avisos++);

    await device.usarSimulador(true);
    expect(avisos, 0);

    await device.usarSimulador(false);
    expect(device.canal, same(wifi));
    expect(device.isConnected, isFalse);
    device.dispose();
  });

  test('todas las órdenes salen por la estrategia activa', () async {
    final device = build();

    expect(await device.turnOn(zone: 2, durationMinutes: 1, durationSeconds: 10), isTrue);
    await device.usarSimulador(true);
    await device.getStatus();
    await device.turnOn(zone: 1);
    await device.turnOff(zone: 1);
    await device.turnOff();
    await device.syncClock(DateTime(2026, 12, 8, 3, 45));
    await device.syncSchedules([
      {'id': 'a'},
    ]);
    await device.deleteSchedule('a');
    await device.setScheduleActive('a', true);
    await device.setSmart(zone: 1, enabled: true, threshold: 55);

    expect(wifi.pedidos, ['encender {zone: 2, duration: 1, seconds: 10}']);
    expect(simulado.pedidos, [
      'estado',
      'encender {zone: 1, duration: 0}',
      'apagar {zone: 1}',
      'apagar {}',
      'ponerEnHora {local: 2026-12-08T03:45:00}',
      'programaciones {schedules: [{id: a}]}',
      'borrarProgramacion {id: a}',
      'activarProgramacion {id: a, active: true}',
      'riegoInteligente {zone: 1, enabled: true, threshold: 55}',
    ]);
    device.dispose();
  });

  test('si el programador no responde o rechaza la orden, devuelve falso', () async {
    final device = build();
    wifi.respuesta = null;
    expect(await device.turnOn(), isFalse);
    expect(await device.turnOff(), isFalse);
    expect(await device.getStatus(), isNull);

    wifi.respuesta = {'ok': false};
    expect(await device.syncSchedules([]), isFalse);
    expect(await device.setSmart(zone: 1, enabled: false, threshold: 60), isFalse);
    device.dispose();
  });

  test('el estado de la válvula se refleja y desde el simulador no se rota la clave real', () async {
    final device = build();
    await device.getStatus();
    expect(device.valveOpen, isTrue);
    await device.turnOff();
    expect(device.valveOpen, isFalse);

    await device.usarSimulador(true);
    expect(await device.rotateToken(), isFalse);
    expect(simulado.pedidos.where((p) => p.startsWith('cambiarClave')), isEmpty);
    device.dispose();
  });

  test('con el programador simulado real, el contexto enciende una zona de verdad en memoria', () async {
    final device = build(canalSimulado: ComunicacionSimulada());
    await device.usarSimulador(true);

    expect(await device.turnOn(zone: 2), isTrue);
    final estado = (await device.getStatus())!;

    expect(estado['firmware'], 'sim');
    expect(estado['valve'], isTrue);
    device.dispose();
  });
}
