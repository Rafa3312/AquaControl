import '../../models/zone.dart';
import 'canal_comunicacion.dart';

class _Zona {
  bool abierta = false;
  bool manual = false;
  DateTime? apagarA;
  bool inteligente = false;
  int umbral = 60;
}

/// Estrategia: **programador simulado** en memoria. Responde igual que el
/// firmware (mismo formato de /status), así que la app funciona completa sin el
/// ESP32: encender, apagar, duración exacta y programaciones a su hora.
///
/// No riega nada de verdad y no tiene sensores: la app muestra "Sin sensor",
/// como un programador sin sensores conectados.
class ComunicacionSimulada implements CanalComunicacion {
  final DateTime Function() _reloj;
  final Map<int, _Zona> _zonas = {for (final id in Zones.ids) id: _Zona()};
  List<Map<String, dynamic>> _programaciones = [];

  /// Programaciones ya disparadas ("id|fecha") para no repetirlas el mismo día.
  final Set<String> _disparadas = {};

  static const int _maxMinutos = 120;

  ComunicacionSimulada({DateTime Function()? reloj}) : _reloj = reloj ?? DateTime.now;

  @override
  String get nombre => 'Simulador';

  @override
  bool get disponible => true;

  /// El simulador no riega de verdad: no tiene historial (para ver uno completo
  /// está el modo demostración de Reportes).
  @override
  Future<Map<String, dynamic>?> consultarHistorial() async => {'ok': true, 'records': <Object>[]};

  @override
  Future<Map<String, dynamic>?> consultarEstado() async {
    _avanzar();
    final ahora = _reloj();
    String dos(int n) => n.toString().padLeft(2, '0');
    String hora(DateTime t) => '${dos(t.hour)}:${dos(t.minute)}';
    final conTiempo = _zonas.values.where((z) => z.abierta && z.apagarA != null).toList();

    return {
      'online': true,
      'valve': _zonas.values.any((z) => z.abierta),
      'manual': _zonas.values.any((z) => z.abierta && z.manual),
      'paired': true,
      'mode': 'normal',
      'device': 'SIMULA',
      'firmware': 'sim',
      'zoneCount': Zones.count,
      'schedules': _programaciones.length,
      'rtc': '${ahora.year}-${dos(ahora.month)}-${dos(ahora.day)}'
          'T${dos(ahora.hour)}:${dos(ahora.minute)}:${dos(ahora.second)}',
      'rain': {'valid': false, 'raw': 0, 'raining': false},
      'zones': [
        for (final entrada in _zonas.entries)
          {
            'id': entrada.key,
            'valve': entrada.value.abierta,
            'manual': entrada.value.abierta && entrada.value.manual,
            'fault': false,
            if (entrada.value.abierta && entrada.value.apagarA != null)
              'stopAt': hora(entrada.value.apagarA!),
            'moisture': {'valid': false, 'raw': 0},
            'smart': {'enabled': entrada.value.inteligente, 'threshold': entrada.value.umbral},
          },
      ],
      if (conTiempo.isNotEmpty) 'stopAt': hora(conTiempo.first.apagarA!),
    };
  }

  @override
  Future<Map<String, dynamic>?> enviarComando(Comando comando, [Map<String, dynamic> datos = const {}]) async {
    _avanzar();
    switch (comando) {
      case Comando.encender:
        return _encender(datos);
      case Comando.apagar:
        final id = datos['zone'];
        if (id == null) {
          for (final z in _zonas.values) {
            _cerrar(z);
          }
        } else {
          final zona = _zonas[id];
          if (zona == null) return _error('Zona invalida');
          _cerrar(zona);
        }
        return {'ok': true, 'valve': false};
      case Comando.programaciones:
        final lista = datos['schedules'];
        if (lista is! List || lista.length > 10) return _error('schedules requerido');
        _programaciones = [for (final p in lista) Map<String, dynamic>.from(p as Map)];
        return {'ok': true, 'count': _programaciones.length};
      case Comando.borrarProgramacion:
        _programaciones.removeWhere((p) => p['id'] == datos['id']);
        return {'ok': true};
      case Comando.activarProgramacion:
        for (final p in _programaciones) {
          if (p['id'] == datos['id']) p['active'] = datos['active'] == true;
        }
        return {'ok': true};
      case Comando.riegoInteligente:
        final zona = _zonas[datos['zone']];
        final umbral = datos['threshold'];
        if (zona == null || umbral is! int || umbral < 10 || umbral > 90) {
          return _error('Zona o umbral invalido');
        }
        zona.inteligente = datos['enabled'] == true;
        zona.umbral = umbral;
        return {'ok': true};
      case Comando.ponerEnHora:
      case Comando.cambiarClave:
      case Comando.desvincular:
        return {'ok': true};
    }
  }

  Map<String, dynamic> _encender(Map<String, dynamic> datos) {
    final id = datos['zone'] ?? 1;
    final zona = _zonas[id];
    if (zona == null) return _error('Zona invalida');
    final minutos = datos['duration'] ?? 0;
    final segundos = datos['seconds'] ?? 0;
    if (minutos is! int || minutos < 0 || minutos > _maxMinutos) return _error('Duracion invalida');
    if (segundos is! int || segundos < 0 || segundos > _maxMinutos * 60) {
      return _error('Segundos invalidos');
    }
    if (zona.abierta) return {'ok': false, 'message': 'Ya encendido', 'valve': true};
    _abrir(zona, manual: true, segundos: segundos > 0 ? segundos : minutos * 60);
    return {'ok': true, 'zone': id, 'valve': true};
  }

  Map<String, dynamic> _error(String mensaje) => {'ok': false, 'error': mensaje};

  void _abrir(_Zona zona, {required bool manual, required int segundos}) {
    zona.abierta = true;
    zona.manual = manual;
    zona.apagarA = segundos > 0 ? _reloj().add(Duration(seconds: segundos)) : null;
  }

  void _cerrar(_Zona zona) {
    zona.abierta = false;
    zona.manual = false;
    zona.apagarA = null;
  }

  /// Pone al día el programador: apaga lo que ya cumplió su tiempo y dispara
  /// las programaciones en su minuto (igual que el firmware: nunca antes).
  void _avanzar() {
    final ahora = _reloj();
    for (final z in _zonas.values) {
      if (z.abierta && z.apagarA != null && !ahora.isBefore(z.apagarA!)) _cerrar(z);
    }
    final dia = ahora.weekday - 1; // 0 = lunes, como en la app y el firmware
    for (final p in _programaciones) {
      if (p['active'] != true) continue;
      if (((p['days'] ?? 0) as int) & (1 << dia) == 0) continue;
      if (p['startHour'] != ahora.hour || p['startMinute'] != ahora.minute) continue;
      final zona = _zonas[p['zone'] ?? 1];
      if (zona == null || zona.abierta) continue;
      if (!_disparadas.add('${p['id']}|${ahora.year}-${ahora.month}-${ahora.day}')) continue;
      _abrir(zona, manual: false, segundos: ((p['duration'] ?? 0) as int) * 60);
    }
  }
}
