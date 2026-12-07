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

## 3. El riego programado empieza 11 s tarde y el contador se reinicia (prueba en el teléfono)

Probado en un ESP32 real el 6 de diciembre de 2026: una programación puesta a las 4:18 empezó
a las 4:18:11 y terminó a las 4:22:11. Al cerrar la app por completo y abrirla con el riego en
curso, el contador volvía a 00:00 aunque faltaban 20 s; y al acabar el riego el contador
seguía corriendo hasta que se tocaba la pantalla.

**Causas y correcciones:**

- **11 s tarde:** la app solo ponía en hora el reloj del programador si difería más de 20 s del
  teléfono. Ahora el límite es de **5 s** (`DeviceClock.maxDriftSeconds`), así el riego llega al
  minuto que se eligió en el teléfono.
- **Contador reiniciado:** la app contaba desde el momento en que *notaba* el riego. El
  firmware v3.9 reporta en `GET /status`, por zona, `elapsed` (segundos regando) y `remaining`
  (segundos que faltan). La app calcula la hora de inicio con `elapsed`, y si el contador se
  desvía más de 3 s lo corrige. Con un firmware anterior se cuenta como antes.
- **Contador que sigue al acabar:** con `remaining`, la app consulta el estado **1 s después de
  la hora de fin** sin esperar al sondeo de 5 s.
- **Cuenta regresiva:** si el riego tiene hora de fin (programado o prueba corta), la tarjeta de la
  zona muestra **lo que falta** ("Quedan 04:32") en lugar de lo transcurrido, y la línea de avance
  usa la hora de fin exacta. El riego manual sin duración sigue contando hacia arriba. Al cerrar y
  abrir la app el tiempo sigue igual porque sale del programador (`remaining`), no de la app.
  Al llegar a 0 la app consulta cada segundo hasta que la válvula cierra.
- El banner de arranque del monitor serie decía "v3.3" escrito a mano; ahora usa `FW_VERSION`.

## 4. Reportes vacío sin las Cloud Functions (plan Spark)

El historial de Reportes lo escribía la Cloud Function `deviceHistory`, y las funciones piden el
plan Blaze (tarjeta). Sin ellas el ESP32 guardaba los riegos (48 en su memoria) pero Reportes
salía vacío.

**Corrección (firmware v4.0 y app):**

- El firmware responde `GET /history` (con el token de vinculación) con los riegos de su
  memoria, en el mismo formato que mandaría a la nube.
- La app los lee al abrir y al entrar a Reportes, los guarda en el teléfono (hasta 12 meses, por
  cuenta, aunque el ESP32 ya los haya reemplazado en su memoria circular) y calcula las
  estadísticas por día. Tienen el mismo id que usa la función, así que si algún día se despliega
  la nube no se repiten: gana el dato de Firestore.
- Al eliminar la cuenta en "Mis datos" también se borra el historial guardado en el teléfono.

**Límite:** el historial solo llega al teléfono cuando está en la misma red que el programador;
no se comparte entre teléfonos. Con la nube desplegada se vería desde cualquier lugar.

## Pruebas

- App: `riego_programado_y_prueba_test.dart` (prueba corta, sondeo, reloj y envío de
  programaciones), `contador_riego_test.dart` (contador al reabrir y al terminar) y
  `scheduler_service_test.dart` (programación nueva activa).
- App: `historial_local_test.dart` (historial leído del ESP32, memoria del teléfono y mezcla con
  Firestore).
- Firmware en la PC: `firmware/tests/schedule_logic_test.cpp` (20 verificaciones: no dispara
  a las 3:43 ni a las 3:44:59, sí de 3:45:00 a 3:45:59, límites del día y duración en segundos).
