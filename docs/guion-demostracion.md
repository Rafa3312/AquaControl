# Guion de la demostración — AquaControl v1.3.0

Duración objetivo: **12 a 15 minutos**. Deben estar **todos los integrantes**; el reparto
sugerido es una propuesta, se puede cambiar.

## Antes de empezar (30 minutos antes)

- [ ] ESP32 energizado, firmware **v4.0**, en la misma red Wi-Fi que el teléfono. Abrir
      `http://<ip-del-programador>/status` y ver que responde.
- [ ] Teléfono principal con el APK `AquaControl-v1.3.0.apk` instalado y la sesión de la cuenta
      de prueba abierta. Segundo teléfono (invitado) con la app instalada.
- [ ] Sensor de **lluvia seco** y conectado a VP (GPIO36). Sensor de **humedad** en una
      maceta con tierra, conectado a GPIO32. Un vaso con agua o un atomizador.
- [ ] Reloj del programador en hora (la app lo corrige si difiere más de 5 s).
- [ ] Navegador con: la consola de Firebase (Authentication y Firestore), el repositorio, la
      pestaña *Actions* y *Pull requests*.
- [ ] **Plan B** listo: si el Wi-Fi falla, usar un punto de acceso del teléfono o el
      **simulador** (Configuración → Conexión con el programador).
- [ ] Programar a mano un riego de la zona 1 para dentro de unos 10 minutos si se quiere
      mostrar "a su hora"; si no, se crea durante la demo.

## Secuencia

| # | Tiempo | Quién | Qué se hace | Qué se dice |
|---|---|---|---|---|
| 1 | 1 min | Todos | Presentarse con nombre y rol | Equipo, producto y para qué sirve |
| 2 | 1 min | Product Owner | Mostrar el diagrama de arquitectura | App + nodo ESP32 que riega sin Internet + Firebase; consume Open-Meteo |
| 3 | 1 min | Mobile | Cerrar sesión, **iniciar sesión** (y mostrar la biometría) | Firebase Auth, contraseña nunca guardada, claves en Keystore |
| 4 | 1 min | Mobile | **Inicio**: estado del programador, zonas y navegación deslizante; modo claro y oscuro | Diseño Cristal, español e inglés |
| 5 | 2 min | Firmware | **Riego manual** de la zona 1 de 5 minutos: se ve la **cuenta regresiva**. Cerrar la app desde las pestañas y volver a abrirla: sigue igual. Apagar | El contador lo calcula el programador, no la app |
| 6 | 1 min | Firmware | **Sensor de humedad**: con tierra seca y con tierra húmeda se ve el porcentaje; zona 2 "Sin sensor" | Riego inteligente: completo, reducido a la mitad u omitido según el umbral |
| 7 | 1 min | Firmware | **Sensor de lluvia**: rociar el sensor y ver "Lloviendo"; un riego programado se **pospone por lluvia** | Prioridad: lluvia, luego humedad, luego lo programado; reintento cada 15 min |
| 8 | 1 min | Mobile | **Programas**: crear una programación y ver que riega a su hora | Se guarda en el ESP32, riega aunque no haya Internet |
| 9 | 1 min | QA | **Reportes**: historial de riegos y consumo de agua (Hoy, Semana) | Se lee del ESP32 y se guarda en el teléfono |
| 10 | 1 min | Mobile | **Clima** (Open-Meteo): tocar "Usar mi ubicación" y mostrar el **permiso** | API de terceros; solo pide el permiso al usarlo; si se niega, se busca la ciudad |
| 11 | 2 min | QA | **Compartir acceso**: invitar al correo del segundo teléfono, aceptar (correo verificado), encender una zona desde el invitado y **revocar** | El invitado solo controla; no ve historial ni datos; al revocar se cambia la clave del programador |
| 12 | 1 min | Mobile | **Respaldo y restauración** con la vista previa y la confirmación; **Mis datos** (consultar, corregir, eliminar) | Protección de datos personales y derechos del usuario |
| 13 | 1 min | Product Owner | Configuración → cambiar a **Simulador** y volver al Wi-Fi | Patrón Strategy: el canal se cambia sin tocar la lógica |
| 14 | 1 min | Scrum Master | Firebase (usuarios y colecciones) y **GitHub**: PR, Actions en verde, tags, Contributors | Gitflow, Conventional Commits, CI y SonarCloud |
| 15 | 1 min | Todos | Cierre con los **límites conocidos** (abajo) | Decirlos nosotros antes de que pregunten |

## Qué decir sobre lo que no está

- "Las **Cloud Functions** (notificaciones push, alertas de falla y aviso de sin conexión) están
  programadas y probadas en el repositorio, pero no se desplegaron porque el plan gratuito de
  Firebase no las permite. El historial por eso se lee del programador."
- "El **sensor de humedad** está solo en la zona 1; la zona 2 no tiene sensor y la app lo
  indica."
- "Si **llueve durante un riego**, ese riego no se detiene (el aspersor moja el sensor); sí se
  pospone el siguiente."
- "Las **invitaciones** no se mandan por correo: la persona las ve al iniciar sesión."
- "El APK está firmado en modo de depuración; es para instalar y evaluar."

## Si algo falla

| Problema | Qué hacer |
|---|---|
| El teléfono no ve al programador | Verificar que estén en la misma red; usar el punto de acceso del teléfono; o pasar al simulador |
| El ESP32 no responde | Reiniciarlo con el botón **EN** y esperar 10 s a que conecte |
| Reportes vacío | Abrir Reportes con el programador conectado (la lectura ocurre al entrar) |
| El sensor de lluvia no marca lluvia | Esperar 5 minutos después del último riego o reiniciar el ESP32 |
| No llega el correo de verificación | Revisar spam o usar la cuenta de invitado ya verificada |

## Preguntas probables

- **¿Dónde está la base de datos?** Cloud Firestore; mostrar la consola.
- **¿Cómo protegen los datos?** Autenticación, reglas por usuario, correo verificado,
  almacenamiento seguro, HTTPS con la nube y token en el programador.
- **¿Qué API consumen?** Open-Meteo, con el permiso de ubicación aproximada.
- **¿Qué patrón usaron?** Strategy, para el canal de comunicación.
- **¿Funciona sin Internet?** Sí: el ESP32 ejecuta sus horarios con su reloj y la app lo controla
  por la red local.
