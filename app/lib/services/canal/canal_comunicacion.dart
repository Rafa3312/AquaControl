/// Patrón **Strategy** (planeación, "Aplicación de un patrón de diseño").
///
/// Problema: la forma de hablar con el programador estaba escrita dentro del
/// gestor, así que agregar otro canal obligaba a modificarlo.
///
/// - **Estrategia:** [CanalComunicacion] (consultarEstado y enviarComando).
/// - **Estrategias concretas:** `ComunicacionWifiLocal` (HTTP al ESP32 en la red
///   local) y `ComunicacionSimulada` (programador en memoria, para demostrar y
///   probar la app sin el equipo).
/// - **Contexto:** `DeviceProvider`, que solo conoce la interfaz y puede cambiar
///   de canal en tiempo de ejecución (principio abierto/cerrado: un canal nuevo,
///   por ejemplo por la nube, no obliga a modificarlo).
library;

/// Órdenes que entiende el programador (mismas rutas que el firmware).
enum Comando {
  encender('/on'),
  apagar('/off'),
  programaciones('/schedules'),
  borrarProgramacion('/schedules/delete'),
  activarProgramacion('/schedules/active'),
  riegoInteligente('/smart'),
  ponerEnHora('/sync-time'),
  cambiarClave('/rotate-token'),
  desvincular('/reset');

  const Comando(this.ruta);
  final String ruta;
}

abstract class CanalComunicacion {
  /// Nombre para mostrar en la app.
  String get nombre;

  /// El canal tiene lo necesario para enviar (dirección y clave, si aplica).
  bool get disponible;

  /// Estado del programador (formato de GET /status) o null si no respondió.
  Future<Map<String, dynamic>?> consultarEstado();

  /// Riegos que guarda el programador (formato de GET /history, firmware v4.0
  /// o mayor) o null si no respondió.
  Future<Map<String, dynamic>?> consultarHistorial();

  /// Envía una orden. Devuelve la respuesta (`{"ok": true, ...}`) o null si no
  /// respondió.
  Future<Map<String, dynamic>?> enviarComando(Comando comando, [Map<String, dynamic> datos = const {}]);
}
