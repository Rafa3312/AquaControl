# Diseño de interfaz: "La franja del día"

## Idea

Quien usa la app quiere saber tres cosas de un vistazo: si hay agua corriendo, qué falta por
regar hoy y cómo encender o apagar una zona.

- **Franja del día** (elemento propio): las 24 horas, un carril por zona, los riegos
  programados (llenos si ya pasaron, en contorno si faltan) y la hora actual.
- **Tarjeta por zona:** estado en grande, iconos de lo que tiene activo, menú "⋯" (prueba rápida
  y riego inteligente) y un **botón redondo** para regar o detener. Mientras riega, la tarjeta se
  llena de agua.
- **Barra de navegación flotante** en forma de píldora y acciones del encabezado agrupadas.

## Colores (con significado)

| Uso | Claro | Oscuro |
|---|---|---|
| Fondo | `#EEF4F2` | `#0E211E` |
| Superficie | `#FFFFFF` | `#17312C` |
| Texto | `#10302B` | `#E9F3F0` |
| Agua: acciones y zona 1 | `#0A6596` | `#6CC2EE` |
| Hoja: zona 2 y estados correctos | `#2F6B41` | `#8CCB9B` |
| Tierra: humedad del suelo | `#855332` | `#D6A47D` |
| Alerta | `#B3261E` | `#FF9A90` |

Una prueba automática comprueba que **todo texto tenga contraste de 4.5:1 o más** en los dos
modos.

## Tipografías

- **Atkinson Hyperlegible** (Braille Institute) para el texto: diseñada para leerse con facilidad,
  útil a pleno sol.
- **Bricolage Grotesque** para estados y números grandes.

Ambas con licencia OFL, incluidas en `app/assets/fonts/` con sus licencias.

## Modo claro y oscuro

**Configuración → Apariencia:** Claro, Oscuro o Automático (el del teléfono, por defecto). La
preferencia es de cada teléfono.

## Código

| Parte | Archivo |
|---|---|
| Colores por modo | `app/lib/theme/app_colors.dart` (`context.colors`) |
| Temas y tipografías | `app/lib/theme/app_theme.dart` |
| Franja del día | `app/lib/screens/home/widgets/day_strip.dart`, `app/lib/models/day_plan.dart` |
| Tarjeta de zona y menú | `zone_card.dart`, `zone_actions_sheet.dart` |
| Pruebas | `app/test/screens/diseno_test.dart` |

Las demás pantallas heredan colores y tipografías sin cambiar su acomodo.
