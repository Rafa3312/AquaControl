# Sprint 10 — Configuración de cuenta, acceso compartido y respaldo

- **Semana:** del 02/11/2026 al 06/11/2026
- **Rama / PR:** `feature/sprint-10-cuenta-compartir-respaldo` → `develop`
- **Versión al cierre:** app `1.2.0+3` (se sube en la siguiente release) · firmware `v3.8`

## Objetivo del Sprint

Permitir uso compartido y configuración avanzada de la cuenta: preferencias (HU-15), acceso
compartido al programador (HU-17) y respaldo y restauración de la configuración (HU-19).

## Criterios de aceptación (Product Owner)

### HU-15 — Configuración y preferencias

1. **Configuración** (menú de perfil): idioma **español / inglés**, unidades de agua **litros /
   galones**, notificaciones y "Mis datos".
2. **Todo se guarda en litros**; la unidad solo cambia lo que se muestra y lo que se escribe
   (el caudal escrito en gal/min se convierte). Las conversiones se prueban de **ida y vuelta**.
3. El catálogo de textos (`app_strings.dart`) tiene cada clave en los dos idiomas (lo verifica
   una prueba). Cubre navegación, Reportes, Configuración, Compartir acceso, Respaldo y Mis
   datos; **las demás pantallas heredadas siguen en español** (pendiente).
4. **Mis datos:** consultar qué se guarda (zonas, avisos, historial, resúmenes, respaldos,
   accesos), **corregir el nombre** y **eliminar la cuenta con todos sus datos**. Si Firebase pide
   iniciar sesión de nuevo, la app lo indica.

### HU-17 — Acceso compartido

5. El dueño **invita por correo** (hasta **5 personas**), ve la lista de quién tiene acceso
   (pendiente o activo) y **revoca** a cada uno.
6. **Permisos del invitado:** enciende y apaga las zonas y ve el estado. **No** cambia
   programaciones, ni ve el historial, los avisos, los respaldos ni los datos de la cuenta del
   dueño.
7. **Seguridad:** el invitado debe tener el **correo verificado** para aceptar (si no, alguien
   podría registrarse con el correo de otra persona y aceptar su invitación). Las reglas de
   Firestore lo imponen y la app ofrece enviar el correo de verificación.
8. **Revocación:** se borra el acceso y la app del dueño **cambia la clave local del
   programador** (`POST /rotate-token`), de modo que el token que el invitado tenía guardado
   deja de funcionar. **Límite documentado:** si el programador no estaba en la red Wi-Fi del
   dueño al revocar, el invitado conserva su clave local hasta que el dueño pulse **Cambiar clave
   local** (la app lo avisa).
9. La invitación **no manda un correo**: queda registrada y la persona la ve al iniciar sesión
   con ese correo (verificado). El dueño debe avisarle.

### HU-19 — Respaldo y restauración

10. **Respaldo** de programaciones, zonas (nombre, riego inteligente, umbral, caudal) y
    preferencias; se guardan los **últimos 5** y se muestra la fecha del último.
11. **Restaurar** muestra siempre **qué se reemplaza** (cuántas programaciones y zonas) y pide
    **confirmación**. Al confirmar se escriben las zonas, se reemplazan las programaciones, se
    aplican las preferencias y se **sincronizan al ESP32** (programaciones y riego inteligente).
12. **Respaldos de versiones anteriores del modelo:** un respaldo anterior a la Zona 2 solo cubre
    la zona 1, y restaurarlo **conserva** las programaciones de la zona 2 (antes se borraban).

## Datos y reglas en Firestore

| Ruta | Qué guarda | Reglas |
|---|---|---|
| `users/{dueño}/shares/{correo}` | invitación: `email`, `status` (`pending`/`active`), `role: control`, `ownerName`, `invitedAt`, y al aceptar `acceptedAt` y `guestUid` | el dueño crea (solo `pending`, correo en minúsculas, no a sí mismo) y borra; el invitado verificado acepta (solo cambia `status`, `acceptedAt`, `guestUid`) o la deja |
| `devices/{dueño}` | token e IP del programador | lo lee el dueño **o un invitado activo y verificado** |
| `users/{uid}/backups/{id}` | `schemaVersion` (1 o 2), `createdAt`, `schedules` (≤10), `zones` (≤2), `preferences` | el dueño crea, lee y borra; **no se editan** |
| `/{path=**}/shares/{correo}` | (consulta del invitado) | lee solo las invitaciones de su propio correo verificado |

"Mis datos" necesita borrar: el dueño ahora puede **borrar** (no crear ni editar) su historial,
resúmenes diarios, estado de conexión y límite de alertas.

## Contrato ESP32 (firmware v3.8)

`POST /rotate-token` con `{"token": "<clave nueva de ≥32 caracteres>"}` y el token actual en
`Authorization`. Guarda la clave nueva y la anterior deja de servir. Tras cambiarla, la app del
dueño actualiza `devices/{uid}.token`; durante esos instantes los avisos del ESP32 pueden recibir
401 y se reintentan (el historial no se pierde).

## Sprint Backlog

| ID | Tarea | Responsable(s) | Estado |
|---|---|---|---|
| SB10-01 | Configuración y preferencias: idioma, unidades, notificaciones y "Mis datos" | Milton Becerra, Kevin Colín | Implementado (`settings_screen.dart`, `my_data_screen.dart`, `app_strings.dart`, `units.dart`) |
| SB10-02 | Acceso compartido: invitar por correo, lista, permisos del invitado y revocación | Kevin Colín, Milton Becerra | Implementado (`access_provider.dart`, `share_access_screen.dart`) |
| SB10-03 | Seguridad del acceso compartido: reglas de Firestore y clave local del firmware | Esryil Vidales, Kevin Colín | Implementado (reglas, `/rotate-token`); falta probar la revocación con el ESP32 |
| SB10-04 | Respaldo y restauración con confirmación y sincronización al ESP32 | Milton Becerra, Esryil Vidales | Implementado (`backup.dart`, `backup_provider.dart`, `backup_screen.dart`) |
| SB10-05 | Pruebas: unidades, invitaciones, respaldo, reglas en el CI y prueba larga con dos usuarios | Kevin Colín, Edgar Suárez | Pruebas automáticas hechas; falta la prueba de 48 h con dos teléfonos |
| SB10-06 | Arrastre del Sprint 9: resultado de la prueba de 72 h sin Internet | Uriel Romero, Edgar Suárez | Tarea del equipo con evidencia (ver el reporte) |

## Pruebas

| Tipo | Qué se probó | Resultado |
|---|---|---|
| Unitarias (CI) | Unidades de ida y vuelta, catálogo en dos idiomas, respaldo (versión 1 y 2, mezcla de zonas) | ✅ |
| Unitarias (CI) | Preferencias, respaldo (5 máximo, restauración, valores inválidos), acceso compartido (validaciones, revocar y rotar, aceptar, recordar al invitado, verificación) y "Mis datos" (borrado de más de 400 registros) | ✅ |
| Widget (CI) | Compartir acceso (invitar, revocar con confirmación, aceptar, verificación, inglés) y Respaldo (vista previa y confirmación) | ✅ |
| Reglas (CI) | 26 pruebas nuevas en `sharing.rules.test.js`: el invitado solo lee el token, no ve datos del dueño, no acepta sin correo verificado, no edita su invitación | ✅ |
| Compilación | Firmware v3.8 para ESP32 | ✅ |
| Hardware | Revocación con el ESP32 en red (clave rotada) y sin red (límite) | Pendiente |
| Hardware | Prueba de 48 h con dos teléfonos (dueño e invitado) | Pendiente |

## Pendientes

- Probar con el ESP32 que un invitado revocado es rechazado tras rotar la clave.
- Traducir al inglés las pantallas heredadas (Inicio, Zonas, Programas, Perfil, login).
- Desplegar las reglas (`firebase deploy --only firestore`).
- La invitación no envía correo (haría falta la extensión *Trigger Email* o un servicio de correo).
- Al eliminar la cuenta, el programador sigue vinculado con su clave local; conviene desvincularlo
  antes (Reconectar dispositivo → restablecer).
