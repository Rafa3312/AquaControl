# Sprint 09 — Alertas de fallas y modo sin conexión

- **Semana:** del 26/10/2026 al 30/10/2026
- **Rama / PR:** `feature/sprint-09-alertas-sin-conexion` → `develop`
- **Versión al cierre:** app `1.2.0+3` (se sube en la siguiente release) · firmware `v3.7`

## Objetivo del Sprint

Aumentar la confiabilidad del sistema ante fallas y pérdida de conexión: la app avisa de las
fallas (HU-12) y el programador sigue regando según lo programado aunque se pierda la conexión
(HU-13).

## Criterios de aceptación (Product Owner)

### HU-12 — Alertas de fallas

1. Catálogo de fallas con **severidad**:

   | Falla | Severidad | Qué hace el sistema |
   |---|---|---|
   | Válvula atascada o desconectada | **Crítica** | Apaga la zona por seguridad y avisa |
   | Programador sin conexión | **Crítica** | El servidor lo detecta por falta de latidos y avisa |
   | Sensor de humedad sin lectura | Advertencia | Riega lo programado y avisa |
   | Sensor de lluvia sin lectura | Advertencia | Riega según programación y humedad y avisa |

   El caudal anormal del catálogo del Sprint 8 **no se implementa**: el programador no tiene
   sensor de flujo (queda como mejora).
2. **Una alerta por tipo de falla (y zona) cada 30 minutos**, para que un Wi-Fi inestable no
   genere decenas de avisos repetidos.
3. La notificación **resalta la falla** (rojo) frente a los avisos normales de inicio y fin.
4. **Detalle de alerta:** tipo de falla, severidad, zona, hora, qué pasó, qué hacer y el botón
   **Marcar como resuelta**. Una alerta resuelta deja de contar en la campana.
5. La alerta no lleva datos sensibles (solo tipo, zona y texto).

### HU-13 — Modo sin conexión

6. Sin Internet ni app, el programador **sigue ejecutando sus horarios** con el reloj RTC y los
   guarda en su memoria; los registros de riego se **sincronizan al reconectar** sin duplicados
   (Sprint 8).
7. Reconexión Wi-Fi **automática con esperas crecientes** (5 s, 10 s, 20 s… hasta 5 min), no un
   solo intento.
8. La app muestra **"Sin conexión con el programador"** en el Dashboard, desde cuándo es el
   último estado y que los riegos programados continúan. Muestra el último estado guardado
   (humedad, lluvia, última decisión) en lugar de pantallas vacías.
9. El historial se ve sin Internet con la caché de Firestore (activa por defecto en Android e
   iOS).

## Cómo se detecta "sin conexión"

El programador **no puede avisar que está desconectado**, así que:

1. Manda un **latido cada 30 s** a `POST /deviceHeartbeat` (con su rssi, tiempo encendido y
   versión).
2. Una función programada (`checkOffline`, **cada 5 min**) marca como "sin conexión" a quien
   lleva **más de 10 min** sin latidos y manda una alerta crítica, **una sola vez** hasta que
   vuelva.
3. Cuando llega un latido de un programador marcado sin conexión, avisa **"Programador
   reconectado"**.

Si el Wi-Fi cae y vuelve en menos de 30 min, la regla de una alerta por tipo cada 30 min evita
repetir el aviso.

## Contrato

`POST /deviceHeartbeat` (token Bearer de la vinculación):

```json
{ "uid": "…", "device": "A1B2C3", "rssi": -61, "uptime": 3600, "firmware": "3.7" }
```

Los avisos de falla siguen usando `POST /deviceEvent` (`fail`, `sensor`, `rainsensor`). Los
documentos de `users/{uid}/notifications` ahora llevan `level` (`critical`, `warning`, `info`)
y `resolved`. El estado de conexión vive en `deviceStatus/{uid}` (solo lectura para el dueño).
El límite de frecuencia en `users/{uid}/alertState/{tipo_zona}` (solo el servidor).

`GET /status` agrega `"net": {"rssi": -61, "wifiRetries": 0, "hbOk": 120, "hbFail": 0}`.

## Detección de la válvula (firmware v3.7)

`reliability.h` (con pruebas en la PC): se **ignoran los primeros 300 ms** al activar el relé
(la corriente de arranque disparaba falsas alarmas de válvula atascada) y la falta de corriente
debe durar **1 s seguido** para confirmarse; una lectura buena reinicia la cuenta. Requiere el
sensor de retroalimentación en `ZONE_SENSE_PINS` y `FAULT_DETECTION true` (viene en `false`
porque sin sensor la entrada flota y daría fallas falsas).

## Sprint Backlog

| ID | Tarea | Responsable(s) | Estado |
|---|---|---|---|
| SB9-01 | Detección de fallas en el firmware: válvula, sensor y falta de conexión (latido cada 30 s), con severidades | Esryil Vidales, Edgar Suárez | Implementado (`reliability.h`, v3.7); falta calibrar con el banco de fallas |
| SB9-02 | Alertas de falla en la app: Cloud Function con FCM, notificación resaltada y "Detalle de alerta" | Kevin Colín, Milton Becerra | Implementado (`deliver.js`, `alert_detail_screen.dart`) |
| SB9-03 | Modo sin conexión en el programador: RTC, reconexión Wi-Fi y cola local de registros | Esryil Vidales, Edgar Suárez | Implementado (reconexión con esperas crecientes); falta prueba física |
| SB9-04 | App sin conexión: indicador en el Dashboard y caché del último estado e historial | Milton Becerra, Kevin Colín | Implementado (`offline_banner.dart`, `status_cache.dart`) |
| SB9-05 | Seguridad y pruebas de fallas: pruebas de laboratorio y prueba de 72 h sin conexión | Kevin Colín, Edgar Suárez | Pruebas automáticas hechas; falta la prueba de 72 h y el banco de fallas |

## Pruebas

| Tipo | Qué se probó | Resultado |
|---|---|---|
| Unitarias (PC, C++) | `reliability_test.cpp`: corriente de arranque, confirmación de 1 s, reinicio, latido de 30 s con desborde de `millis()` y esperas de reconexión (29 verificaciones) | ✅ |
| Unitarias (CI) | Catálogo de fallas, límite de 30 min, latido y decisión de "sin conexión" (`alerts.test.js`, 10 pruebas) | ✅ |
| Integración (CI) | Emulador de Firestore: una alerta por tipo cada 30 min, push con prioridad alta, sin conexión a los 10 min, una sola vez, reconexión y Wi-Fi inestable (`deliver.test.js`, 11 pruebas) | ✅ |
| Reglas (CI) | Resolver alertas solo cambia `resolved`; estado de conexión y límite de frecuencia solo del servidor (6 pruebas nuevas) | ✅ |
| Unitarias y widget (CI) | App: severidad, `needsAttention`, catálogo, resolver, detalle de alerta, caché del estado y aviso de conexión (20 pruebas) | ✅ |
| Hardware | Válvula desconectada o en corto, sensor en falla, corte de Wi-Fi, Internet y energía | Pendiente |
| Hardware | Prueba de 72 h sin Internet con el RTC | Pendiente |

## Pendientes

- Desplegar `deviceHeartbeat` y `checkOffline` (plan Blaze; la función programada usa Cloud
  Scheduler) y llenar `HEARTBEAT_URL`, `EVENT_URL` y `HISTORY_URL` en el firmware.
- Conectar el sensor de retroalimentación de la válvula, poner `FAULT_DETECTION true` y calibrar
  `FAULT_CONFIRM_MS` con el banco de fallas.
- La prueba de 72 h sin Internet y las pruebas de laboratorio de cada día son del equipo.
- Push en iOS sigue pendiente (clave APNs).
