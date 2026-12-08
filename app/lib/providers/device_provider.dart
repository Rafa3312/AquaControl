import 'dart:async';
import '../utils/device_clock.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:uuid/uuid.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../services/canal/canal_comunicacion.dart';
import '../services/canal/comunicacion_simulada.dart';
import '../services/canal/comunicacion_wifi_local.dart';

/// Estado de conexión con el ESP32
enum DeviceConnectionState { disconnected, searching, found, paired, error }

/// Maneja todo lo relacionado con el ESP32:
///   - Descubrimiento en la red local (mDNS + fallback IP)
///   - Vinculación con token seguro
///   - Almacenamiento del token en Firestore + SecureStorage
///   - Comandos HTTP autenticados (on/off/schedules)
class DeviceProvider extends ChangeNotifier {
  final _secure    = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  final FirebaseFirestore _firestore;
  final FirebaseAuth      _auth;

  // ── Estado ──────────────────────────────────────────────────────────────
  DeviceConnectionState _connState = DeviceConnectionState.disconnected;
  String?  _deviceIp;
  String?  _deviceToken;
  String?  _deviceId;      // nombre/hostname del ESP32
  String?  _controlUid;    // dueño del programador cuando esta cuenta es invitada (Sprint 10)
  bool     _valveOpen   = false;
  String?  _lastError;
  bool     _checking    = false;

  DeviceConnectionState get connState   => _connState;
  bool   get isConnected  => _simulando || _connState == DeviceConnectionState.paired;

  // ── Patrón Strategy: el canal con el que se habla con el programador ─────
  static const _simulatorKey = 'canal_simulador';
  bool _simulando = false;
  late final CanalComunicacion _wifi = _wifiInyectado ?? ComunicacionWifiLocal(
    ip: () => _deviceIp,
    token: () => _deviceToken,
    alResponder: _handleStatusCode,
    alPerderConexion: _onConnectionLost,
    timeout: _timeout,
    puerto: _port,
  );
  final CanalComunicacion? _wifiInyectado;
  final CanalComunicacion _simulado;

  /// Canal en uso. El resto de la clase solo conoce la interfaz.
  CanalComunicacion get canal => _simulando ? _simulado : _wifi;

  /// Se usa el programador simulado (no se está regando de verdad).
  bool get simulando => _simulando;

  /// Cambia de estrategia en tiempo de ejecución y recuerda la elección.
  Future<void> usarSimulador(bool activar) async {
    if (activar == _simulando) return;
    // Se pasa por "desconectado" para que las programaciones se vuelvan a
    // enviar al canal nuevo al reconectar
    _simulando = false;
    _setState(DeviceConnectionState.disconnected);
    _simulando = activar;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_simulatorKey, activar);
    if (!activar) await checkConnection();
  }

  Future<void> _loadChannel() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_simulatorKey) == true && !_simulando) {
      _simulando = true;
      notifyListeners();
    }
  }
  bool   get valveOpen    => _valveOpen;

  /// Esta cuenta controla el programador de otra persona (acceso compartido).
  bool   get isGuest      => _controlUid != null;
  String get deviceIp     => _deviceIp ?? '';
  String get deviceId     => _deviceId ?? '';
  String? get lastError   => _lastError;

  static const _mdnsHost  = 'aquacontrol.local';
  static const _port      = 80;
  static const _timeout   = Duration(seconds: 5);

  StreamSubscription<User?>? _authSub;

  /// En la app se usan Firebase y los canales reales; las pruebas inyectan
  /// sustitutos, de modo que el contexto del patrón se prueba sin Firebase.
  DeviceProvider({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    CanalComunicacion? canalWifi,
    CanalComunicacion? canalSimulado,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _wifiInyectado = canalWifi,
        _simulado = canalSimulado ?? ComunicacionSimulada() {
    // Se carga el token cada vez que cambia la sesión: al abrir la app el
    // usuario puede no haber iniciado sesión todavía.
    _authSub = _auth.authStateChanges().listen(_onAuthChanged);
    _loadChannel();
  }

  Future<void> _onAuthChanged(User? user) async {
    if (user == null) {
      _deviceToken = null;
      _deviceIp    = null;
      _deviceId    = null;
      _controlUid  = null;
      _setState(DeviceConnectionState.disconnected);
      return;
    }
    await _loadLocalToken();
    if (_deviceToken != null && _deviceIp != null) {
      // Intentar reconexión automática en segundo plano
      _tryConnect(_deviceIp!);
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DESCUBRIMIENTO
  // ══════════════════════════════════════════════════════════════════════════

  /// Intenta encontrar el ESP32.
  /// 1. mDNS  →  aquacontrol.local
  /// 2. IP guardada previamente
  /// 3. Escaneo de subnet /24
  Future<String?> discover({void Function(String)? onProgress}) async {
    _setState(DeviceConnectionState.searching);
    _lastError = null;

    // ── 1. mDNS ─────────────────────────────────────────────────────────────
    onProgress?.call('Buscando via mDNS...');
    final mdnsIp = await _resolveMDNS();
    if (mdnsIp != null) {
      debugPrint('[Device] mDNS → $mdnsIp');
      _deviceIp = mdnsIp;
      _setState(DeviceConnectionState.found);
      return mdnsIp;
    }

    // ── 2. Última IP conocida ────────────────────────────────────────────────
    if (_deviceIp != null) {
      onProgress?.call('Probando última IP conocida...');
      if (await _pingDevice(_deviceIp!)) {
        debugPrint('[Device] IP cache hit → $_deviceIp');
        _setState(DeviceConnectionState.found);
        return _deviceIp;
      }
    }

    // ── 3. Escaneo de subnet ─────────────────────────────────────────────────
    onProgress?.call('Escaneando red local...');
    final found = await _scanSubnet(onProgress: onProgress);
    if (found != null) {
      _deviceIp = found;
      _setState(DeviceConnectionState.found);
      return found;
    }

    _lastError = 'No se encontró el dispositivo en la red';
    _setState(DeviceConnectionState.error);
    return null;
  }

  Future<String?> _resolveMDNS() async {
    try {
      // InternetAddress.lookup funciona con mDNS en iOS y Android >= 12
      // con el flag de red correctamente configurado.
      final results = await InternetAddress.lookup(_mdnsHost)
          .timeout(const Duration(seconds: 3));
      if (results.isNotEmpty) {
        final ip = results.first.address;
        if (await _pingDevice(ip)) return ip;
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _scanSubnet({void Function(String)? onProgress}) async {
    // Obtener IP local para deducir la subnet
    final localIp = await _getLocalIp();
    if (localIp == null) return null;

    final parts   = localIp.split('.');
    if (parts.length != 4) return null;
    final subnet  = '${parts[0]}.${parts[1]}.${parts[2]}';

    debugPrint('[Device] Escaneando $subnet.0/24...');

    // Escanear en grupos paralelos de 20 para ser más rápido
    for (int group = 1; group <= 254; group += 20) {
      final end  = (group + 19).clamp(1, 254);
      onProgress?.call('Escaneando $subnet.$group – $subnet.$end');

      final futures = <Future<String?>>[];
      for (int i = group; i <= end; i++) {
        futures.add(_pingDevice('$subnet.$i').then((ok) => ok ? '$subnet.$i' : null));
      }

      final results = await Future.wait(futures);
      final hit = results.firstWhere((r) => r != null, orElse: () => null);
      if (hit != null) {
        debugPrint('[Device] Encontrado en $hit');
        return hit;
      }
    }
    return null;
  }

  Future<bool> _pingDevice(String ip) async {
    try {
      final res = await http
          .get(Uri.parse('http://$ip:$_port/status'))
          .timeout(const Duration(seconds: 2));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        return json['online'] == true;
      }
    } catch (_) {}
    return false;
  }

  Future<String?> _getLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && addr.address.startsWith('192.168')) {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // VINCULACIÓN (PAIRING)
  // ══════════════════════════════════════════════════════════════════════════

  /// Resultado del intento de pairing
  /// null = éxito
  /// String = mensaje de error
  /// 'ALREADY_PAIRED' = ESP ya tiene token (recuperar o resetear)
  static const _alreadyPaired = 'ALREADY_PAIRED';

  Future<String?> pairDevice(String ip) async {
    final user = _auth.currentUser;
    if (user == null) return 'No hay sesión activa';

    // ── 1. Intentar pairing normal con token nuevo ─────────────────────────
    final newToken = const Uuid().v4();
    try {
      final res = await http.post(
        Uri.parse('http://$ip:$_port/pair'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'token': newToken, 'uid': user.uid}),
      ).timeout(_timeout);

      if (res.statusCode == 200) {
        // Pairing exitoso → guardar y listo
        return await _savePairing(ip: ip, token: newToken, uid: user.uid);
      }

      if (res.statusCode == 403) {
        // ESP ya tiene token → intentar recuperar
        return _alreadyPaired;
      }

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return body['error'] ?? 'Error (${res.statusCode})';

    } catch (e) {
      return 'Sin conexión con el dispositivo: $e';
    }
  }

  /// Llamar cuando pairDevice devuelve 'ALREADY_PAIRED'.
  /// Intenta usar el token que ya tenemos en SecureStorage o Firestore.
  /// Devuelve null si tuvo éxito, mensaje de error si no.
  Future<String?> recoverPairing(String ip) async {
    final user = _auth.currentUser;
    if (user == null) return 'No hay sesión activa';

    // Buscar token en SecureStorage primero, luego en Firestore
    String? token = await _secure.read(key: 'device_token_${user.uid}');
    if (token == null) {
      await _fetchTokenFromFirestore(user.uid);
      token = _deviceToken;
    }

    if (token == null) {
      return 'NO_TOKEN'; // sin token local → necesita factory reset
    }

    // Verificar que el ESP acepta ese token haciendo GET /status con él
    try {
      final res = await http.get(
        Uri.parse('http://$ip:$_port/status'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(_timeout);

      if (res.statusCode == 200) {
        // El token funciona → restaurar Firestore y listo
        _deviceToken = token;
        _deviceIp    = ip;
        _deviceId    = _mdnsHost;
        await _savePairingFirestore(ip: ip, token: token, uid: user.uid);
        await _secure.write(key: 'device_token_${user.uid}', value: token);
        await _secure.write(key: 'device_ip_${user.uid}',    value: ip);
        _setState(DeviceConnectionState.paired);
        debugPrint('[Device] Pairing recuperado con token existente');
        return null; // éxito
      }

      if (res.statusCode == 401) {
        return 'NO_TOKEN'; // token local no coincide con el del ESP → reset
      }

      return 'Error inesperado (${res.statusCode})';
    } catch (e) {
      return 'Sin conexión: $e';
    }
  }

  Future<String?> _savePairing({
    required String ip,
    required String token,
    required String uid,
  }) async {
    await _secure.write(key: 'device_token_$uid', value: token);
    await _secure.write(key: 'device_ip_$uid',    value: ip);
    await _savePairingFirestore(ip: ip, token: token, uid: uid);
    _deviceToken = token;
    _deviceIp    = ip;
    _deviceId    = _mdnsHost;
    _valveOpen   = false;
    _setState(DeviceConnectionState.paired);
    return null;
  }

  Future<void> _savePairingFirestore({
    required String ip,
    required String token,
    required String uid,
  }) async {
    await _firestore.collection('devices').doc(uid).set({
      'token':    token,
      'ip':       ip,
      'hostname': _mdnsHost,
      'pairedAt': FieldValue.serverTimestamp(),
      'uid':      uid,
    });
  }

  /// Carga el token desde SecureStorage. Si no está, lo busca en Firestore.
  Future<void> _loadLocalToken() async {
    final user = _auth.currentUser;
    if (user == null) return;

    // Un invitado usa el token del dueño (devices/{dueño}, que las reglas solo
    // le dejan leer mientras su acceso esté activo)
    final uid = _controlUid ?? user.uid;
    _deviceToken = await _secure.read(key: 'device_token_$uid');
    _deviceIp    = await _secure.read(key: 'device_ip_$uid');

    if (_deviceToken == null) {
      // Intentar recuperar de Firestore
      await _fetchTokenFromFirestore(uid);
    }
  }

  /// Controla el programador de [ownerUid] (acceso compartido) o, con null,
  /// el propio. Vuelve a buscar el token y a conectarse.
  Future<void> setControlUid(String? ownerUid) async {
    final own = _auth.currentUser?.uid;
    _controlUid = (ownerUid == null || ownerUid == own) ? null : ownerUid;
    _deviceToken = null;
    _deviceIp = null;
    _setState(DeviceConnectionState.disconnected);
    await _loadLocalToken();
    if (_deviceToken != null && _deviceIp != null) await _tryConnect(_deviceIp!);
  }

  /// Cambia la clave local del programador (el dueño, al revocar un acceso):
  /// el token anterior, que el invitado tenía guardado, deja de funcionar.
  /// Requiere conexión Wi-Fi con el programador. Devuelve true si se cambió.
  Future<bool> rotateToken() async {
    if (isGuest || _simulando || _deviceToken == null) return false;
    final user = _auth.currentUser;
    if (user == null) return false;
    final newToken = const Uuid().v4();
    final res = await canal.enviarComando(Comando.cambiarClave, {'token': newToken});
    if (res == null || res['ok'] != true) return false;

    _deviceToken = newToken;
    await _secure.write(key: 'device_token_${user.uid}', value: newToken);
    try {
      await _firestore.collection('devices').doc(user.uid).set({
        'uid': user.uid,
        'token': newToken,
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('[Device] No se pudo guardar la clave nueva en la cuenta: $e');
    }
    return true;
  }

  Future<void> _fetchTokenFromFirestore(String uid) async {
    try {
      final doc = await _firestore.collection('devices').doc(uid).get();
      if (doc.exists) {
        final data = doc.data()!;
        _deviceToken = data['token'] as String?;
        _deviceIp    = data['ip']    as String?;
        _deviceId    = data['hostname'] as String?;

        if (_deviceToken != null) {
          // Guardar localmente para no depender de Firestore cada vez
          await _secure.write(key: 'device_token_$uid', value: _deviceToken!);
          if (_deviceIp != null) {
            await _secure.write(key: 'device_ip_$uid', value: _deviceIp!);
          }
          debugPrint('[Device] Token recuperado de Firestore');
        }
      }
    } catch (e) {
      debugPrint('[Device] Error al leer Firestore: $e');
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // RECONEXIÓN AUTOMÁTICA
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _tryConnect(String ip) async {
    if (_checking) return;
    _checking = true;
    final ok = await _pingDevice(ip);
    if (ok) {
      _setState(DeviceConnectionState.paired);
    } else {
      _setState(DeviceConnectionState.disconnected);
    }
    _checking = false;
  }

  /// Llamar periódicamente o cuando la app vuelve al primer plano
  Future<void> checkConnection() async {
    if (_deviceIp == null) {
      await _loadLocalToken();
    }
    if (_deviceIp != null) {
      await _tryConnect(_deviceIp!);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // COMANDOS (se envían por el canal elegido)
  // ══════════════════════════════════════════════════════════════════════════

  Future<Map<String, dynamic>?> getStatus() async {
    try {
      final res = await canal.consultarEstado();
      if (res != null) {
        // Solo se avisa si algo cambió: quien escucha (IrrigationProvider)
        // vuelve a consultar el estado al recibir un aviso, y avisar siempre
        // formaba un ciclo sin fin de consultas.
        final abierta = res['valve'] == true;
        if (abierta != _valveOpen) {
          _valveOpen = abierta;
          notifyListeners();
        }
      }
      return res;
    } catch (_) { return null; }
  }

  /// Riegos guardados en el programador (null si no respondió o es un firmware
  /// anterior a v4.0 que no tiene /history).
  Future<Map<String, dynamic>?> getHistory() async {
    try {
      final res = await canal.consultarHistorial();
      return res != null && res['ok'] == true ? res : null;
    } catch (_) {
      return null;
    }
  }

  /// Enciende una zona (1..Zones.count).
  /// [durationSeconds] > 0 pide una prueba corta (firmware v3.6 o mayor).
  Future<bool> turnOn({
    int zone = 1,
    int durationMinutes = 0,
    int durationSeconds = 0,
  }) async {
    final res = await canal.enviarComando(Comando.encender, {
      'zone': zone,
      'duration': durationMinutes,
      if (durationSeconds > 0) 'seconds': durationSeconds,
    });
    if (res != null && res['ok'] == true) {
      _valveOpen = true;
      notifyListeners();
      return true;
    }
    return false;
  }

  /// Apaga una zona; sin [zone] apaga todas.
  Future<bool> turnOff({int? zone}) async {
    final res = await canal.enviarComando(Comando.apagar, zone == null ? {} : {'zone': zone});
    if (res != null && res['ok'] == true) {
      _valveOpen = false;
      notifyListeners();
      return true;
    }
    return false;
  }

  /// Pone en hora el reloj del programador con la hora local del teléfono
  /// (no depende de Internet). Requiere firmware v3.6 o mayor.
  Future<bool> syncClock(DateTime phoneLocal) async {
    final res = await canal.enviarComando(Comando.ponerEnHora, {'local': DeviceClock.format(phoneLocal)});
    return res != null && res['ok'] == true;
  }

  /// Empuja todas las programaciones al ESP32 (replace total)
  Future<bool> syncSchedules(List<Map<String, dynamic>> schedules) async {
    final res = await canal.enviarComando(Comando.programaciones, {'schedules': schedules});
    return res != null && res['ok'] == true;
  }

  Future<bool> deleteSchedule(String id) async {
    final res = await canal.enviarComando(Comando.borrarProgramacion, {'id': id});
    return res != null && res['ok'] == true;
  }

  Future<bool> setScheduleActive(String id, bool active) async {
    final res = await canal.enviarComando(Comando.activarProgramacion, {'id': id, 'active': active});
    return res != null && res['ok'] == true;
  }

  /// Configura el riego inteligente de una zona (firmware v3.3 o mayor).
  Future<bool> setSmart({
    required int zone,
    required bool enabled,
    required int threshold,
  }) async {
    final res = await canal.enviarComando(Comando.riegoInteligente, {
      'zone': zone,
      'enabled': enabled,
      'threshold': threshold,
    });
    return res != null && res['ok'] == true;
  }

  // ── Respuestas del canal Wi-Fi ────────────────────────────────────────────

  void _handleStatusCode(int statusCode) {
    if (statusCode == 401) {
      debugPrint('[Device] Token inválido — limpiar y reconectar');
      _setState(DeviceConnectionState.error);
      _lastError = 'Token inválido. Reconecta el dispositivo.';
    } else if (statusCode == 200 &&
               _connState != DeviceConnectionState.paired) {
      _setState(DeviceConnectionState.paired);
    }
  }

  void _onConnectionLost() {
    if (_connState == DeviceConnectionState.paired) {
      _setState(DeviceConnectionState.disconnected);
      debugPrint('[Device] Conexión perdida');
    }
  }



  /// Espera a que el ESP vuelva a estar en línea tras un reinicio.
  /// Prueba mDNS primero (rápido), luego la última IP conocida.
  /// Devuelve true si lo encontró.
  Future<bool> waitForDeviceOnline() async {
    // Intentar mDNS
    final mdnsIp = await _resolveMDNS();
    if (mdnsIp != null) {
      _deviceIp = mdnsIp;
      return true;
    }
    // Intentar última IP conocida
    if (_deviceIp != null && await _pingDevice(_deviceIp!)) {
      return true;
    }
    return false;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // MODO SETUP (cuando el ESP está en SoftAP)
  // ══════════════════════════════════════════════════════════════════════════

  /// Detecta si el celular está conectado a la red WiFi del ESP32 en modo setup.
  /// El ESP en setup tiene IP fija 192.168.4.1
  Future<bool> detectSetupMode() async {
    try {
      final res = await http
          .get(Uri.parse('http://192.168.4.1/setup/info'))
          .timeout(const Duration(seconds: 3));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        return json['mode'] == 'setup';
      }
    } catch (_) {}
    return false;
  }

  /// Envía las credenciales WiFi al ESP32 cuando está en modo setup.
  Future<String?> configureWiFi(String ssid, String password) async {
    try {
      final res = await http.post(
        Uri.parse('http://192.168.4.1/setup'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'ssid=${Uri.encodeComponent(ssid)}&pass=${Uri.encodeComponent(password)}',
      ).timeout(_timeout);

      if (res.statusCode == 200) {
        return null; // OK, ESP se reiniciará y conectará al WiFi
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return body['error'] ?? 'Error al guardar WiFi';
    } catch (e) {
      return 'Error de conexión: $e';
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // FACTORY RESET CON PIN
  // ══════════════════════════════════════════════════════════════════════════

  /// Envía /reset al ESP sin token (el PIN actúa como credencial única).
  /// Útil cuando el token del ESP y el de la app no coinciden.
  Future<String?> factoryResetWithPin(String ip, String pin) async {
    try {
      // El reset no requiere Bearer token — usa el PIN derivado del MAC
      final res = await http.post(
        Uri.parse('http://$ip:$_port/reset-pin'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'pin': pin}),
      ).timeout(_timeout);

      if (res.statusCode == 200) {
        // Limpiar datos locales también
        final user = _auth.currentUser;
        if (user != null) {
          await _secure.delete(key: 'device_token_${user.uid}');
          await _secure.delete(key: 'device_ip_${user.uid}');
          await _firestore.collection('devices').doc(user.uid).delete()
              .catchError((_) {});
        }
        _deviceToken = null;
        _deviceIp    = null;
        _deviceId    = null;
        _setState(DeviceConnectionState.disconnected);
        return null; // éxito
      }

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return body['error'] ?? 'Error al resetear (${res.statusCode})';

    } catch (e) {
      return 'Sin conexión con el dispositivo';
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // RESET / DESVINCULACIÓN
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> unpair() async {
    // Intentar factory reset en el ESP (puede fallar si no hay conexión)
    await _wifi.enviarComando(Comando.desvincular);

    final user = _auth.currentUser;
    if (user != null) {
      await _secure.delete(key: 'device_token_${user.uid}');
      await _secure.delete(key: 'device_ip_${user.uid}');
      await _firestore.collection('devices').doc(user.uid).delete();
    }

    _deviceToken = null;
    _deviceIp    = null;
    _deviceId    = null;
    _valveOpen   = false;
    _setState(DeviceConnectionState.disconnected);
  }

  void _setState(DeviceConnectionState s) {
    _connState = s;
    notifyListeners();
  }
}
