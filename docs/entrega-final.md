# Entrega final — AquaControl v1.3.0

Programador de riego automatizado con app móvil (Flutter), nodo ESP32 y servicios en la nube
(Firebase). Este documento une los Sprints, relaciona cada requisito de la asignación con lo
que se implementó y dónde está la evidencia, y dice con claridad qué **no** está o qué tiene
límites.

| Dato | Valor |
|---|---|
| Repositorio | https://github.com/Rafa3312/AquaControl |
| Versión de la app | `1.3.0+4` (tag `v1.3.0` sobre `main`) |
| Firmware del programador | `v4.0` (`firmware/AquaControl_v3_secure`) |
| APK | `AquaControl-v1.3.0.apk` (compilado desde el tag `v1.3.0`) |
| Plataforma | Android (Flutter 3.27.3), nodo ESP32 |

## 1. Integración de los Sprints

El detalle de cada Sprint está en `docs/sprints/` y los reportes semanales en la carpeta del
curso (Desarrollo Móvil).

| Sprint | Objetivo | Estado | Documento |
|---|---|---|---|
| 1 | Bases técnicas y vinculación app–programador | Terminado | línea base |
| 2 | Control manual del riego | Terminado | línea base |
| 3 | Programación automática de riegos | Terminado | línea base |
| 4 | Autenticación de usuario | Terminado | línea base |
| 5 | Múltiples zonas y notificaciones | Terminado | [sprint-05](sprints/sprint-05.md) |
| 6 | Riego por humedad del suelo | Terminado | [sprint-06](sprints/sprint-06.md) |
| 7 | Riego por condiciones climáticas (lluvia) | Terminado | [sprint-07](sprints/sprint-07.md) |
| 8 | Historial y estadísticas | Terminado | [sprint-08](sprints/sprint-08.md) |
| 9 | Confiabilidad ante fallas | Terminado | [sprint-09](sprints/sprint-09.md) |
| 10 | Configuración de cuenta, acceso compartido y respaldo | Terminado | [sprint-10](sprints/sprint-10.md) |
| Entrega final | Integración, API de terceros, patrón de diseño, rediseño, sensores reales y correcciones | Terminado | este documento, [api-de-terceros](api-de-terceros.md), [arquitectura-y-patrones](arquitectura-y-patrones.md), [correcciones-riego](correcciones-riego.md) |

Lo agregado en la entrega final:

- **API de terceros** (Open-Meteo) con permiso de ubicación y manejo de errores.
- **Patrón Strategy** para el canal de comunicación con el programador (Wi-Fi local o simulador).
- **Rediseño "Cristal"** (modo claro y oscuro, navegación deslizante).
- **Riego programado a su hora**, contador con **cuenta regresiva** que sobrevive al cierre de
  la app y reloj del programador sincronizado.
- **Historial de riegos leído del propio ESP32** (firmware v4.0), sin Cloud Functions.
- **Sensores reales** probados: lluvia (módulo de nivel de agua) y humedad HW-080 en la zona 1.

## 2. Características obligatorias

### 2.1 Servicios en la nube (base de datos y autenticación)

- **Autenticación:** Firebase Authentication con correo y contraseña (registro, inicio de
  sesión, recuperar contraseña) y desbloqueo biométrico opcional.
- **Base de datos:** Cloud Firestore. Operaciones que se pueden mostrar en la app:

| Operación | Dónde se ve | Ruta en Firestore |
|---|---|---|
| Crear | Respaldar ahora · Invitar a alguien · Registrar zonas | `users/{uid}/backups`, `users/{uid}/shares/{correo}`, `users/{uid}/zones` |
| Consultar | Respaldo (lista), Compartir (lista de usuarios), Mis datos | las mismas |
| Actualizar | Corregir el nombre en Mis datos · aceptar una invitación · configurar una zona | `users/{uid}`, `shares`, `zones` |
| Eliminar | Revocar un acceso · borrar un respaldo · eliminar la cuenta con todos sus datos | todas las anteriores |

- Reglas de seguridad en `firebase/firestore.rules`, con **pruebas automáticas contra el
  emulador** en el CI (job `firestore-rules`).

### 2.2 Protección de datos personales

| Medida | Cómo |
|---|---|
| Autenticación | Firebase Auth; la contraseña nunca se guarda en la app ni en Firestore |
| Autorización | Reglas de Firestore por usuario: cada quien solo lee y escribe lo suyo; el invitado solo lee el token del programador y nada más de la cuenta del dueño |
| Validación | Formato de correo, contraseña de 6 o más caracteres, correo **verificado** para aceptar invitaciones (así nadie acepta con el correo de otra persona) |
| Encriptación en tránsito | HTTPS/TLS con Firebase y con Open-Meteo |
| Almacenamiento seguro | Credenciales y claves en `flutter_secure_storage` (Android Keystore) |
| Programador | Cada petición lleva un token Bearer; la clave se puede rotar (`POST /rotate-token`) al revocar un acceso |
| Minimización | Al clima solo se envían coordenadas redondeadas (~1 km), nunca datos de la cuenta; la ubicación se guarda solo en el teléfono |
| Derechos del usuario | **Mis datos**: consultar qué se guarda, corregir el nombre y eliminar la cuenta con todos sus datos |
| Consentimiento | Las notificaciones requieren que el usuario las active |

Límite: la comunicación app ↔ ESP32 es HTTP dentro de la red local con token Bearer, **no
TLS**; se asume una red Wi-Fi doméstica de confianza.

### 2.3 API de terceros

**Open-Meteo** (pronóstico y búsqueda de ciudad): tarjeta de clima en Inicio, caché de 30
minutos, errores con mensaje propio y respuesta validada. Detalle en
[api-de-terceros.md](api-de-terceros.md). Es un complemento informativo: no cambia el riego;
esa decisión la toma el programador con sus sensores.

### 2.4 Permisos

| Permiso | Para qué | Cuándo se pide |
|---|---|---|
| Notificaciones (`POST_NOTIFICATIONS`) | Avisos de riego y fallas | Al activarlas en la app (con las Cloud Functions desplegadas llegan los avisos) |
| Ubicación aproximada (`ACCESS_COARSE_LOCATION`) | Pronóstico del clima | Solo al tocar "Usar mi ubicación"; si se niega, se puede buscar la ciudad |
| Biometría (`USE_BIOMETRIC`) | Desbloqueo con huella o rostro | Al activarlo |
| Internet y estado de Wi-Fi | Nube y programador | Instalación |

La cámara no se usa (la vinculación no necesita QR), por eso no se solicita.

### 2.5 Interfaces y navegación

Registro e inicio de sesión → vinculación del programador (portal cautivo, mDNS o simulador) →
cuatro pestañas (**Inicio, Zonas, Programas, Reportes**) con barra deslizante → Perfil,
Configuración, Compartir acceso, Respaldo y restauración y Mis datos. Modo claro y oscuro,
español e inglés, litros y galones. Capturas en `Entrega_Final_Capturas/`.

### 2.6 Arquitectura y patrones

- Arquitectura híbrida cliente-servidor con nodo Edge/IoT *offline-first* (el ESP32 ejecuta sus
  horarios sin Internet ni app).
- Capas de la app: presentación (`screens`), lógica (`providers`), datos y comunicación
  (`services`), modelo (`models`).
- **Patrón Strategy**: `CanalComunicacion` con `ComunicacionWifiLocal` y
  `ComunicacionSimulada`; el contexto es `DeviceProvider`. Las mismas pruebas de contrato se
  ejecutan contra las dos. Ver [arquitectura-y-patrones.md](arquitectura-y-patrones.md).

### 2.7 Manejo de errores y validación

Sin Internet, tiempo de espera, programador no disponible, respuestas ilegibles, token
inválido, permisos negados, sesión vencida, sensor sin lectura (el riego sigue lo programado) y
formularios con mensajes claros. Los casos principales tienen prueba automática
(ver el apartado de pruebas).

## 3. Versionamiento y liberación

- **Gitflow ligero:** `main` (protegida, solo PR desde `develop`), `develop`, ramas
  `feature/*`, `fix/*`, `chore/*` y `docs/*`. Reglas en `CONTRIBUTING.md`.
- **Commits** con Conventional Commits, validados por el CI. Cada integrante aparece en
  **Contributors** porque los PR a `develop` se fusionan con *merge commit*.
- **CI** (GitHub Actions): `build-and-test`, `commitlint`, `pr-title`, SonarCloud (cobertura
  de código nuevo ≥ 80 %) y `firestore-rules`.
- **Tags:** `v1.0.0`, `v1.1.0`, `v1.2.0` y `v1.3.0`. Historial de PR en la pestaña *Pull requests*.

## 4. Instalación y funcionamiento en Android

1. Copiar `AquaControl-v1.3.0.apk` al teléfono y abrirlo; permitir instalar de esta fuente.
2. Abrir la app, registrarse o iniciar sesión con la **cuenta de prueba** que entrega el
   equipo (no se publica en el repositorio).
3. Sin hardware: en la pantalla de vinculación elegir **Probar con el simulador**.
4. Con el programador: conectarse a su Wi-Fi de configuración, elegir la red doméstica y
   esperar la vinculación.

Límite: el APK está firmado con la clave de depuración y su id es
`com.example.irrigation_app`; sirve para instalar y evaluar, no para publicar en una tienda.

## 5. Pruebas

| Tipo | Qué cubre | Resultado |
|---|---|---|
| App (`flutter test`) | Modelos, providers, servicios y pantallas | **385** pruebas en verde |
| Firmware (PC, C++) | Historial (360 verificaciones), fallas de válvula (29), programaciones (20), lluvia (21 + 22 con la polaridad del sensor real) y humedad (4 + 3) | todas en verde |
| Cloud Functions y reglas de Firestore (CI, emulador) | Avisos, historial, alertas, reglas por usuario y de acceso compartido | corren en el job `firestore-rules` |
| Compilación del firmware | ESP32, esquema *Minimal SPIFFS* | 61 % de la memoria |
| Hardware (2026-12-08) | Riego manual y programado a su hora, cuenta regresiva, historial desde el ESP32, sensor de lluvia (pospone el riego), sensor de humedad (riego reducido a la mitad), apagado desde la app | probado con el ESP32 y el teléfono |

Las pruebas del Sprint 10 (unidades, invitaciones, respaldo, "Mis datos" y reglas de acceso
compartido) están listadas en [sprint-10.md](sprints/sprint-10.md). La revocación con el ESP32 y
la prueba larga de 48 h con dos teléfonos se describen en el reporte semanal; su registro no
se versiona en el repositorio.

## 6. Acceso a los servicios para la revisión

- **Firebase Console** (Authentication y Firestore): el equipo agrega al docente como
  *Visualizador* del proyecto antes de la revisión. El identificador del proyecto no se publica
  en el repositorio.
- **Cuenta de prueba** y **segunda cuenta** (invitado): se entregan por el medio del curso.
- **Repositorio y CI:** públicos.

## 7. Hardware y maqueta

ESP32 con dos salidas de riego (2 zonas), sensor de lluvia (módulo de nivel de agua en el GPIO36),
sensor de humedad HW-080 (zona 1, GPIO32) y fuente. La **zona 2 no tiene sensor de humedad** y
la app lo indica con "Sin sensor". Para demostrar sin hardware existe el **simulador**.

## 8. Límites conocidos (decirlos en la presentación)

- **Cloud Functions no desplegadas** (el plan gratuito de Firebase no las permite): no hay
  notificaciones push, alertas de falla ni aviso de "sin conexión". El código y sus pruebas
  están en el repositorio y se despliegan con el plan Blaze.
- **Historial:** se lee del ESP32 por Wi-Fi y se guarda en el teléfono; no se comparte entre
  teléfonos. El ESP32 guarda los últimos 48 riegos y la app conserva hasta 12 meses.
- **Lluvia durante un riego propio** no lo detiene (el sensor se ignora mientras riega y 5
  minutos después, porque el aspersor lo moja). Un riego pospuesto reintenta cada 15 minutos.
- **Invitaciones:** no se envían por correo; la persona las ve al iniciar sesión con ese correo
  verificado. Si el programador no está en la red al revocar, el invitado conserva su clave
  local hasta que el dueño la cambie.
- **Sensor de humedad HW-080:** es resistivo y se corroe si está siempre alimentado; la
  calibración está en `moisture.h`.
- **Idioma:** algunas pantallas heredadas siguen solo en español.
