# Arquitectura y patrones de diseño

## Arquitectura seleccionada

**Híbrida cliente-servidor con nodo Edge/IoT (offline-first)**, según la planeación del proyecto.

```
  App móvil (Flutter)
    │  Wi-Fi local, HTTP con token          │  HTTPS (SDK de Firebase)
    ▼                                       ▼
  Programador ESP32 (nodo Edge)  ──HTTPS──▶  Firebase: Auth, Firestore,
  ejecuta horarios sin Internet              Cloud Functions y FCM
```

- El **nodo Edge** (ESP32) guarda y ejecuta sus horarios con su reloj RTC aunque no haya
  Internet ni app.
- La **app** controla el programador directamente por la red local y usa la nube para cuentas,
  historial, respaldos y acceso compartido.
- Además consume la API de terceros Open-Meteo (ver [api-de-terceros.md](api-de-terceros.md)).

## Capas de la app

| Capa | Carpeta | Responsabilidad |
|---|---|---|
| Presentación | `lib/screens` | Pantallas y widgets; no hablan con la red |
| Lógica de aplicación | `lib/providers` | Estado y reglas (gestores) |
| Datos y comunicación | `lib/services` | Programador, API del clima, ubicación, caché |
| Modelo | `lib/models` | Entidades y validaciones puras |

## Patrón Strategy: canal de comunicación

**Problema:** la forma de hablar con el programador estaba escrita dentro del gestor; otro canal
obligaba a modificarlo.

| Rol | Clase |
|---|---|
| Estrategia (interfaz) | `CanalComunicacion`: `consultarEstado()`, `enviarComando()` |
| Estrategia concreta | `ComunicacionWifiLocal`: HTTP al ESP32 con `Authorization: Bearer` |
| Estrategia concreta | `ComunicacionSimulada`: programador en memoria, mismo formato que el firmware |
| Contexto | `DeviceProvider`: solo conoce la interfaz y cambia de canal en tiempo de ejecución |

Código en `app/lib/services/canal/`. El canal se elige en **Configuración → Conexión con el
programador**, o con **Probar con el simulador** en la pantalla de vinculación. Con el simulador
la app muestra siempre el aviso "no se está regando de verdad".

Cumple el principio **abierto/cerrado**: se puede agregar un canal sin modificar el contexto. Las
mismas pruebas de contrato se ejecutan contra las dos estrategias
(`app/test/services/canal_comunicacion_test.dart`).

**Diferencia con la planeación:** el segundo canal previsto era `ComunicacionApiRemota` (control
fuera de la red local a través de la nube). No se implementó: requiere que el programador reciba
órdenes desde la nube. Se implementó en su lugar el canal simulado, que permite demostrar y probar
la app sin el equipo. `ComunicacionApiRemota` queda como mejora y se agregaría como una tercera
estrategia.

## Patrón Observer

**Problema:** varias pantallas necesitan saber cuándo cambia el estado del riego sin que el gestor
conozca sus detalles.

| Rol | Implementación |
|---|---|
| Sujeto observable | Los gestores que extienden `ChangeNotifier` (`IrrigationProvider`, `DeviceProvider`, `HistoryProvider`, `ForecastProvider`…) |
| Notificación | `notifyListeners()` |
| Observadores | Las pantallas con `context.watch` (Dashboard, Reportes, Notificaciones) y `ScheduleSyncer`, que reenvía las programaciones al reconectar |

El paquete `provider` conecta sujetos y observadores desde `main.dart`.

## Otras decisiones

- **Inyección de dependencias** en los constructores (Firestore, reloj, cliente HTTP), para probar
  sin Firebase ni equipo.
- La app consume Firebase con su SDK (sobre HTTPS) en lugar de una API REST propia, que era la
  idea de la planeación; las únicas rutas REST propias son las que usa el ESP32
  (`deviceEvent`, `deviceHistory`, `deviceHeartbeat`).
