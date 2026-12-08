/// Pronóstico del clima de Open-Meteo (API de terceros, https://open-meteo.com).
/// Complementa al sensor de lluvia: informa la probabilidad de lluvia de los
/// próximos días. No cambia el riego por sí solo.
class DayForecast {
  final DateTime date;
  final int weatherCode;
  final double maxTemp;
  final double minTemp;
  final int rainProbability; // %
  final double rainMm;

  const DayForecast({
    required this.date,
    required this.weatherCode,
    required this.maxTemp,
    required this.minTemp,
    required this.rainProbability,
    required this.rainMm,
  });
}

class Forecast {
  /// Desde esta probabilidad se recomienda revisar el riego del día.
  static const int rainLikely = 60;

  final double temperature;
  final int humidity;
  final double precipitation;
  final int weatherCode;
  final List<DayForecast> days;
  final DateTime fetchedAt;

  const Forecast({
    required this.temperature,
    required this.humidity,
    required this.precipitation,
    required this.weatherCode,
    required this.days,
    required this.fetchedAt,
  });

  DayForecast? get today => days.isEmpty ? null : days.first;

  /// Hoy es probable que llueva.
  bool get rainExpectedToday => (today?.rainProbability ?? 0) >= rainLikely;

  /// Lee la respuesta de GET /v1/forecast. Lanza [FormatException] si faltan
  /// datos o tienen un tipo inesperado (no se confía en la respuesta externa).
  factory Forecast.fromJson(Map<String, dynamic> json, DateTime fetchedAt) {
    final current = json['current'];
    final daily = json['daily'];
    if (current is! Map || daily is! Map) {
      throw const FormatException('Respuesta sin "current" o "daily"');
    }
    num number(Object? v, String field) {
      if (v is num) return v;
      throw FormatException('Campo inválido: $field');
    }

    List<dynamic> list(String field) {
      final v = daily[field];
      if (v is List) return v;
      throw FormatException('Campo inválido: daily.$field');
    }

    final dates = list('time');
    final codes = list('weather_code');
    final max = list('temperature_2m_max');
    final min = list('temperature_2m_min');
    final probability = list('precipitation_probability_max');
    final sum = list('precipitation_sum');
    if ([codes, max, min, probability, sum].any((l) => l.length < dates.length)) {
      throw const FormatException('Listas diarias incompletas');
    }

    final days = <DayForecast>[];
    for (var i = 0; i < dates.length; i++) {
      final date = DateTime.tryParse('${dates[i]}');
      if (date == null) throw const FormatException('Fecha inválida');
      days.add(DayForecast(
        date: date,
        weatherCode: number(codes[i], 'weather_code').toInt(),
        maxTemp: number(max[i], 'temperature_2m_max').toDouble(),
        minTemp: number(min[i], 'temperature_2m_min').toDouble(),
        // la probabilidad puede venir vacía en algunas regiones: se toma 0
        rainProbability: (probability[i] is num ? probability[i] as num : 0).toInt().clamp(0, 100),
        rainMm: (sum[i] is num ? sum[i] as num : 0).toDouble(),
      ));
    }

    return Forecast(
      temperature: number(current['temperature_2m'], 'temperature_2m').toDouble(),
      humidity: number(current['relative_humidity_2m'], 'relative_humidity_2m').toInt(),
      precipitation: number(current['precipitation'], 'precipitation').toDouble(),
      weatherCode: number(current['weather_code'], 'weather_code').toInt(),
      days: days,
      fetchedAt: fetchedAt,
    );
  }

  /// Clave del texto que describe un código de clima (estándar WMO).
  static String conditionKey(int code) {
    if (code == 0) return 'weather.clear';
    if (code <= 3) return 'weather.cloudy';
    if (code == 45 || code == 48) return 'weather.fog';
    if (code >= 51 && code <= 57) return 'weather.drizzle';
    if ((code >= 61 && code <= 67) || (code >= 80 && code <= 82)) return 'weather.rain';
    if ((code >= 71 && code <= 77) || code == 85 || code == 86) return 'weather.snow';
    if (code >= 95) return 'weather.storm';
    return 'weather.cloudy';
  }
}

/// Un lugar elegido: la ubicación del teléfono o una ciudad buscada.
class GeoPlace {
  final String name;
  final String region;
  final double latitude;
  final double longitude;
  const GeoPlace({required this.name, this.region = '', required this.latitude, required this.longitude});

  Map<String, dynamic> toJson() =>
      {'name': name, 'region': region, 'latitude': latitude, 'longitude': longitude};

  /// null si faltan las coordenadas o están fuera de rango.
  static GeoPlace? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final lat = raw['latitude'];
    final lon = raw['longitude'];
    if (lat is! num || lon is! num || lat.abs() > 90 || lon.abs() > 180) return null;
    return GeoPlace(
      name: raw['name'] is String ? raw['name'] as String : '',
      region: raw['region'] is String ? raw['region'] as String : '',
      latitude: lat.toDouble(),
      longitude: lon.toDouble(),
    );
  }
}
