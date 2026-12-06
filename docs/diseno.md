# Diseño de interfaz: "Cristal" con la franja del día

## Idea

Quien usa la app quiere saber tres cosas de un vistazo: si hay agua corriendo, qué falta por
regar hoy y cómo encender o apagar una zona.

- **Franja del día** (elemento propio): las 24 horas, un carril por zona, los riegos
  programados (llenos si ya pasaron, en contorno si faltan) y la hora actual.
- **Tarjeta por zona:** estado en grande, iconos de lo que tiene activo, menú "⋯" (prueba rápida
  y riego inteligente) y un **botón redondo** para regar o detener. Mientras riega, **toda la
  tarjeta se tiñe de verde, más fuerte abajo y transparente arriba**, y una línea fina marca el
  avance del riego.
- **Cristal:** las tarjetas son translúcidas con borde fino, sobre un fondo con tres resplandores
  suaves (azul, cian y ámbar). La barra de abajo flota y desenfoca lo que pasa por debajo.

## Movimiento

- **Barra de abajo:** una píldora se desliza hasta la pestaña elegida (320 ms), como un
  interruptor, en lugar de cambiar de golpe.
- **Pantallas:** al cambiar de pestaña la nueva entra desde el lado hacia el que te mueves, con un
  desvanecido, y la anterior sale hacia el lado contrario. Todas siguen vivas y conservan su
  estado.
- La curva (`cubic-bezier(0.22, 1, 0.36, 1)`) sale del catálogo transitions.dev. Si el teléfono
  tiene quitadas las animaciones, todo cambia al instante.

## Colores (con significado)

| Uso | Claro | Oscuro |
|---|---|---|
| Fondo | `#EEF2F8` | `#0B0F1A` |
| Texto | `#0F172A` | `#F1F5FB` |
| Agua: acciones y zona 1 | `#0749AD` | `#6BB8FF` |
| Zona 2 | `#774300` | `#FFB454` |
| Todo bien | `#157347` | `#4ADE9B` |
| Regando (degradado de la tarjeta) | `#1FA463` | `#3DDC97` |
| Alerta | `#B3261E` | `#FF8A80` |

Azul y ámbar se distinguen también por quienes no ven bien el rojo y el verde. Una prueba
automática comprueba que **todo texto tenga contraste de 4.5:1 o más** en los dos modos, incluso
sobre el cristal encima de cada resplandor y sobre el verde de una zona regando.

## Tipografía

**Manrope** (variable, licencia OFL) para todo; los títulos y números grandes solo cambian de
grosor. Archivo y licencia en `app/assets/fonts/`.

## Modo claro y oscuro

**Configuración → Apariencia:** Claro, Oscuro o Automático (el del teléfono, por defecto). La
preferencia es de cada teléfono.

## Código

| Parte | Archivo |
|---|---|
| Colores por modo | `app/lib/theme/app_colors.dart` (`context.colors`) |
| Temas y tipografía | `app/lib/theme/app_theme.dart` |
| Cristal y fondo con resplandores | `app/lib/theme/glass.dart` |
| Barra deslizante y cambio de pantallas | `app/lib/theme/motion.dart` |
| Franja del día | `app/lib/screens/home/widgets/day_strip.dart`, `app/lib/models/day_plan.dart` |
| Tarjeta de zona y menú | `zone_card.dart`, `zone_actions_sheet.dart` |
| Pruebas | `app/test/screens/diseno_test.dart` |

Las demás pantallas heredan colores y tipografía sin cambiar su acomodo.
