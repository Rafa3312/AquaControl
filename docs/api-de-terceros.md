# API de terceros: pronóstico del clima (Open-Meteo)

La tarjeta **Pronóstico del clima** del Dashboard consume la API pública de
[Open-Meteo](https://open-meteo.com) (gratuita y sin llave para uso no comercial; datos con
licencia CC BY 4.0, por eso la tarjeta cita la fuente).

## Qué consume

| Uso | Petición (HTTPS, GET) | Datos que se envían |
|---|---|---|
| Pronóstico | `api.open-meteo.com/v1/forecast` | latitud y longitud redondeadas a 2 decimales (≈1 km) |
| Buscar ciudad | `geocoding-api.open-meteo.com/v1/search` | nombre de la ciudad e idioma |

No se envía ningún dato de la cuenta (ni correo, ni identificador, ni el programador).

## Permiso de ubicación

- Solo **ubicación aproximada** (`ACCESS_COARSE_LOCATION`).
- La app explica para qué se usa y **solo pide el permiso cuando el usuario toca "Usar mi
  ubicación"**.
- Si se niega, se ofrece **buscar la ciudad** (no requiere permisos). Si está bloqueado, hay un
  botón para abrir los ajustes.
- La ubicación se guarda redondeada y **solo en el teléfono**; "Quitar ubicación" la borra.

## Manejo de errores

Sin Internet o tiempo de espera de 10 s, error del servidor, respuesta ilegible, ubicación
apagada, permiso negado, ciudad no encontrada: cada caso tiene su mensaje. La respuesta externa
se valida antes de usarse. El último pronóstico queda en caché (se renueva a los 30 minutos) y
sin Internet se muestra marcado como "Sin actualizar desde …".

## Relación con el sensor de lluvia

La planeación del proyecto descartó contratar un servicio de clima por costo (RNF-06) y resolvió
la lluvia con un sensor físico. Open-Meteo es gratuito y se agrega como **complemento
informativo** (requisito de la entrega final de consumir una API de terceros): avisa cuando la
probabilidad de lluvia de hoy es de 60% o más, pero **no cambia el riego por sí solo**; esa
decisión sigue en el programador.

## Código y pruebas

| Capa | Archivo |
|---|---|
| Cliente de la API | `app/lib/services/weather_api.dart` |
| Ubicación (interfaz y GPS) | `app/lib/services/location_service.dart` |
| Modelo y validación | `app/lib/models/forecast.dart` |
| Estado y caché | `app/lib/providers/forecast_provider.dart` |
| Interfaz | `app/lib/screens/home/widgets/forecast_card.dart` |

`app/test/providers/forecast_test.dart`: 25 pruebas con respuestas simuladas (parseo y valores
límite, coordenadas redondeadas y HTTPS, cada tipo de error, permisos, caché y la tarjeta). La
prueba en un teléfono con GPS e Internet reales queda en el guion de validación.
