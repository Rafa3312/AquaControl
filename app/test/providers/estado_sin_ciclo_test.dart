import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irrigation_app/providers/device_provider.dart';
import 'package:irrigation_app/providers/irrigation_provider.dart';
import 'package:irrigation_app/services/canal/canal_comunicacion.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SinSesion extends Fake implements FirebaseAuth {
  @override
  User? get currentUser => null;

  @override
  Stream<User?> authStateChanges() => const Stream.empty();
}

/// Canal que responde al instante y cuenta cuántas veces le piden el estado.
class _CanalContador implements CanalComunicacion {
  int consultas = 0;
  bool valvula = false;

  @override
  String get nombre => 'contador';

  @override
  bool get disponible => true;

  @override
  Future<Map<String, dynamic>?> consultarHistorial() async => {'ok': true, 'records': <Object>[]};

  @override
  Future<Map<String, dynamic>?> consultarEstado() async {
    consultas++;
    return {'ok': true, 'valve': valvula};
  }

  @override
  Future<Map<String, dynamic>?> enviarComando(Comando comando, [Map<String, dynamic> datos = const {}]) async =>
      {'ok': true};
}

/// Al cambiar al simulador desde Ajustes la app se congelaba: cada consulta
/// del estado avisaba a IrrigationProvider, que volvía a consultar el estado,
/// sin fin. Estas pruebas fijan que ya no hay ciclo.
void main() {
  late _CanalContador canal;
  late DeviceProvider device;
  late IrrigationProvider irrigation;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    canal = _CanalContador();
    device = DeviceProvider(
      auth: _SinSesion(),
      firestore: FakeFirebaseFirestore(),
      canalWifi: canal,
      canalSimulado: canal,
    );
    irrigation = IrrigationProvider()..setDeviceProvider(device);
  });

  tearDown(() {
    irrigation.dispose();
    device.dispose();
  });

  Future<void> espera() => Future<void>.delayed(const Duration(milliseconds: 200));

  test('al pasar al simulador se consulta el estado una vez, no sin fin', () async {
    await device.usarSimulador(true);
    await espera();

    expect(canal.consultas, inInclusiveRange(1, 3));
    final antes = canal.consultas;
    await espera();
    expect(canal.consultas, antes, reason: 'sin sondeo del temporizador no hay más consultas');
  });

  test('consultar el estado solo avisa cuando la válvula cambia', () async {
    var avisos = 0;
    device.addListener(() => avisos++);

    await device.getStatus();
    await device.getStatus();
    expect(avisos, 0, reason: 'la válvula sigue cerrada');

    canal.valvula = true;
    await device.getStatus();
    await device.getStatus();
    expect(avisos, 1, reason: 'solo el cambio a abierta');
    expect(device.valveOpen, isTrue);
  });
}
