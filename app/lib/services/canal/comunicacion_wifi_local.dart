import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'canal_comunicacion.dart';

/// Estrategia: comunicación directa con el ESP32 por la red Wi-Fi local, con el
/// token de la vinculación (`Authorization: Bearer`).
class ComunicacionWifiLocal implements CanalComunicacion {
  /// Dirección y token actuales (pueden cambiar al vincular o rotar la clave).
  final String? Function() ip;
  final String? Function() token;

  /// Se llama con el código HTTP de cada respuesta (p. ej. 401 = token inválido).
  final void Function(int codigo)? alResponder;

  /// Se llama cuando no se pudo llegar al programador.
  final void Function()? alPerderConexion;

  final http.Client _client;
  final Duration timeout;
  final int puerto;

  ComunicacionWifiLocal({
    required this.ip,
    required this.token,
    this.alResponder,
    this.alPerderConexion,
    http.Client? client,
    this.timeout = const Duration(seconds: 5),
    this.puerto = 80,
  }) : _client = client ?? http.Client();

  @override
  String get nombre => 'Wi-Fi local';

  @override
  bool get disponible => ip() != null && token() != null;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${token()}',
      };

  Uri _url(String ruta) => Uri.parse('http://${ip()}:$puerto$ruta');

  @override
  Future<Map<String, dynamic>?> consultarEstado() =>
      _pedir(() => _client.get(_url('/status'), headers: _headers));

  @override
  Future<Map<String, dynamic>?> consultarHistorial() =>
      _pedir(() => _client.get(_url('/history'), headers: _headers));

  @override
  Future<Map<String, dynamic>?> enviarComando(Comando comando, [Map<String, dynamic> datos = const {}]) =>
      _pedir(() => _client.post(_url(comando.ruta), headers: _headers, body: jsonEncode(datos)));

  Future<Map<String, dynamic>?> _pedir(Future<http.Response> Function() peticion) async {
    if (!disponible) return null;
    try {
      final res = await peticion().timeout(timeout);
      alResponder?.call(res.statusCode);
      final cuerpo = jsonDecode(res.body);
      return cuerpo is Map<String, dynamic> ? cuerpo : null;
    } on SocketException {
      alPerderConexion?.call();
      return null;
    } catch (_) {
      // tiempo agotado o respuesta ilegible: no hay respuesta utilizable
      return null;
    }
  }
}
