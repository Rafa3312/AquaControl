# Correcciones: riego programado y prueba de riego corta

Dos fallas detectadas probando el proyecto, con su causa y su corrección.

## 1. Un riego programado a las 3:45 no se prende (con el teléfono en las 3:43)

Había **cuatro causas posibles**, todas corregidas:

| Causa | Qué pasaba | Corrección |
|---|---|---|
| La programación nueva se creaba **apagada** | `Schedule.isActive` era `false` al crearla: había que encender el interruptor en la lista y, si no, el ESP32 nunca la disparaba | Una programación nueva queda **activa** (y apaga la anterior de su zona, porque solo hay una activa por zona). La app lo avisa al guardar |
| El cambio **no llegaba** al ESP32 | La app solo enviaba las programaciones cuando el usuario las cambiaba y, si en ese instante no estaba conectada, el envío se perdía en silencio | `ScheduleSyncer`: el envío queda pendiente, se repite al reconectar y cada 15 s hasta que el ESP32 confirma |
| El reloj del ESP32 **no coincidía** con el teléfono | El ESP32 solo se ponía en hora por NTP al arrancar; con el RTC desfasado el riego ocurría a otra hora | La app compara `rtc` de `/status` con la hora del teléfono y, si difieren más de 20 s, lo corrige con `POST /sync-time {"local": "AAAA-MM-DDTHH:MM:SS"}` (no necesita Internet) |
| La ventana de disparo era **de ±1 minuto** | Una programación de las 3:45 se disparaba desde las 3:44 (un minuto antes) y se comparaban solo minutos | Dispara en su minuto exacto, **nunca antes**: de las 3:45:00 a las 3:45:59 (`schedule_logic.h`, con pruebas) |

Si aun así no riega, revisa en **Reportes → Historial** el motivo: *Omitido por humedad
suficiente* (riego inteligente) o *Pospuesto por lluvia*. **Sin sensor de lluvia conectado**,
la entrada flotante puede leer "mojado" y posponer todos los riegos: pon
`RAIN_SENSOR_ENABLED false` en el firmware.

**Interruptores de sensores (firmware v3.9).** Sin sensor de humedad pasa lo mismo: la entrada
flota y da porcentajes inventados. `MOISTURE_SENSOR_ENABLED false` (arriba del `.ino`) hace que
toda lectura sea "sin sensor": la app lo muestra así y el riego inteligente riega lo programado
y avisa (falla segura). La versión entregada los trae en `false` porque el equipo de la demo no
tiene esos sensores; al conectarlos, cámbialos a `true` y vuelve a cargar el firmware. La prueba
`firmware/tests/moisture_switch_test.cpp` comprueba el interruptor en la PC.

## 2. La prueba de riego de 10 s no se apaga (el contador vuelve a 0)

**Causa:** el firmware solo entendía minutos, así que la app mandaba la prueba de 10 s como
**1 minuto**. A los 10 s la app solo marcaba la zona como terminada en pantalla; el ESP32
seguía regando y, 5 s después, el sondeo veía la válvula abierta y la volvía a marcar activa
con el contador en 0.

**Corrección:**

- El firmware v3.6 acepta `{"seconds": 10}` en `POST /on`: una prueba de 10 s dura 10 s.
- La app, al cumplirse el tiempo, **apaga la zona en el ESP32** (`POST /off`) y durante 6 s
  ignora que el ESP32 aún la reporte abierta. Si el `/off` nunca llega, tras esos 6 s la
  pantalla vuelve a reflejar la realidad.
- Con un firmware anterior a v3.6 el ESP32 se apaga por el `/off` de la app.

## Pruebas

- App: `riego_programado_y_prueba_test.dart` (prueba corta, sondeo, reloj y envío de
  programaciones) y `scheduler_service_test.dart` (programación nueva activa).
- Firmware en la PC: `firmware/tests/schedule_logic_test.cpp` (20 verificaciones: no dispara
  a las 3:43 ni a las 3:44:59, sí de 3:45:00 a 3:45:59, límites del día y duración en segundos).
