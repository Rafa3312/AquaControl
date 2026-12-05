import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/forecast.dart';

/// Qué salió mal al consultar la API del clima.
enum WeatherError { network, server, format }

class WeatherException implements Exception {
  final WeatherError error;
  const WeatherException(this.error);

  @override
  String toString() => 'WeatherException(${error.name})';
}

/// Cliente de la API de terceros Open-Meteo (gratuita y sin llave para uso no
/// comercial). Solo recibe coordenadas **redondeadas a 2 decimales** (≈1 km) o
/// el nombre de una ciudad: nunca datos de la cuenta.
class WeatherApi {
  static const String forecastHost = 'api.open-meteo.com';
  static const String geocodingHost = 'geocoding-api.open-meteo.com';

  final http.Client _client;
  final Duration timeout;

  WeatherApi({http.Client? client, this.timeout = const Duration(seconds: 10)})
      : _client = client ?? http.Client();

  /// Redondea una coordenada para no enviar la ubicación exacta.
  static double round(double coordinate) => (coordinate * 100).roundToDouble() / 100;

  /// Respuesta cruda de GET /v1/forecast (se guarda en caché tal cual).
  Future<Map<String, dynamic>> forecast(double latitude, double longitude) {
    return _get(Uri.https(forecastHost, '/v1/forecast', {
      'latitude': round(latitude).toString(),
      'longitude': round(longitude).toString(),
      'current': 'temperature_2m,relative_humidity_2m,precipitation,weather_code',
      'daily': 'weather_code,temperature_2m_max,temperature_2m_min,'
          'precipitation_probability_max,precipitation_sum',
      'timezone': 'auto',
      'forecast_days': '3',
    }));
  }

  /// Busca ciudades por nombre (API de geocodificación de Open-Meteo).
  Future<List<GeoPlace>> search(String name, {String language = 'es'}) async {
    final json = await _get(Uri.https(geocodingHost, '/v1/search', {
      'name': name.trim(),
      'count': '6',
      'language': language,
      'format': 'json',
    }));
    final results = json['results'];
    if (results == null) return const []; // sin coincidencias no hay "results"
    if (results is! List) throw const WeatherException(WeatherError.format);
    return [
      for (final r in results)
        if (r is Map)
          if (GeoPlace.tryParse({
            'name': r['name'],
            'region': [r['admin1'], r['country']].whereType<String>().join(', '),
            'latitude': r['latitude'],
            'longitude': r['longitude'],
          })
              case final place?)
            place,
    ];
  }

  Future<Map<String, dynamic>> _get(Uri url) async {
    final http.Response response;
    try {
      response = await _client.get(url).timeout(timeout);
    } catch (_) {
      // sin Internet, DNS o tiempo agotado
      throw const WeatherException(WeatherError.network);
    }
    if (response.statusCode != 200) throw const WeatherException(WeatherError.server);
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // cae al error de formato
    }
    throw const WeatherException(WeatherError.format);
  }
}
