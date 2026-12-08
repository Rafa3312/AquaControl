import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/forecast.dart';
import '../services/location_service.dart';
import '../services/weather_api.dart';

/// Pronóstico del clima para el Dashboard.
///
/// - El permiso de ubicación solo se pide cuando el usuario toca "Usar mi
///   ubicación"; como alternativa puede buscar su ciudad sin dar permisos.
/// - La ubicación se guarda redondeada (≈1 km) y solo en el teléfono.
/// - El último pronóstico queda en caché: sin Internet se sigue mostrando, y se
///   renueva si tiene más de 30 minutos.
class ForecastProvider extends ChangeNotifier {
  static const _placeKey = 'weather_place';
  static const _cacheKey = 'weather_cache';
  static const Duration maxAge = Duration(minutes: 30);

  final WeatherApi _api;
  final LocationService _location;
  final DateTime Function() _clock;

  GeoPlace? _place;
  Forecast? _forecast;
  bool _loading = false;
  String? _errorKey;
  bool _canOpenSettings = false;
  List<GeoPlace> _results = const [];

  ForecastProvider({WeatherApi? api, LocationService? location, DateTime Function()? clock})
      : _api = api ?? WeatherApi(),
        _location = location ?? GeolocatorLocationService(),
        _clock = clock ?? DateTime.now;

  GeoPlace? get place => _place;
  Forecast? get forecast => _forecast;
  bool get loading => _loading;

  /// Clave del texto del último error (o null).
  String? get errorKey => _errorKey;

  /// El permiso se negó para siempre: hay que abrir los ajustes.
  bool get canOpenSettings => _canOpenSettings;
  List<GeoPlace> get results => _results;

  /// El pronóstico mostrado tiene más de 30 minutos (por ejemplo, sin Internet).
  bool get stale => _forecast != null && _clock().difference(_forecast!.fetchedAt) > maxAge;

  /// Al abrir la app: lee lo guardado y renueva el pronóstico si es viejo.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _place = GeoPlace.tryParse(_decode(prefs.getString(_placeKey)));
    final cache = _decode(prefs.getString(_cacheKey));
    if (cache is Map) {
      final at = DateTime.tryParse('${cache['at']}');
      final data = cache['data'];
      if (at != null && data is Map) {
        try {
          _forecast = Forecast.fromJson(Map<String, dynamic>.from(data), at);
        } on FormatException {
          _forecast = null;
        }
      }
    }
    notifyListeners();
    if (_place != null) await refresh();
  }

  /// Pide el permiso de ubicación (si hace falta) y consulta el clima ahí.
  Future<void> useMyLocation(String placeName) async {
    _start();
    final result = await _location.current();
    if (result.status != LocationStatus.ok) {
      _canOpenSettings = result.status == LocationStatus.deniedForever;
      _fail(switch (result.status) {
        LocationStatus.serviceOff => 'weather.error.serviceOff',
        LocationStatus.denied => 'weather.error.denied',
        LocationStatus.deniedForever => 'weather.error.deniedForever',
        _ => 'weather.error.location',
      });
      return;
    }
    await choose(GeoPlace(
      name: placeName,
      latitude: WeatherApi.round(result.latitude!),
      longitude: WeatherApi.round(result.longitude!),
    ));
  }

  Future<void> openSettings() => _location.openSettings();

  /// Busca una ciudad por nombre (no requiere permisos).
  Future<void> search(String name, {String language = 'es'}) async {
    if (name.trim().length < 3) {
      _results = const [];
      _fail('weather.error.shortName');
      return;
    }
    _start();
    try {
      _results = await _api.search(name, language: language);
      if (_results.isEmpty) {
        _fail('weather.error.noResults');
        return;
      }
    } on WeatherException catch (e) {
      _fail(_keyFor(e));
      return;
    }
    _loading = false;
    notifyListeners();
  }

  /// Elige un lugar, lo guarda y consulta su pronóstico.
  Future<void> choose(GeoPlace place) async {
    final changed = _place?.latitude != place.latitude || _place?.longitude != place.longitude;
    _place = place;
    _results = const [];
    if (changed) _forecast = null; // no mostrar el clima de otro lugar
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_placeKey, jsonEncode(place.toJson()));
    await refresh(force: true);
  }

  /// Consulta la API. Sin [force], solo si no hay pronóstico o ya es viejo.
  Future<void> refresh({bool force = false}) async {
    final place = _place;
    if (place == null) return;
    if (!force && _forecast != null && !stale) return;
    _start();
    try {
      final data = await _api.forecast(place.latitude, place.longitude);
      final now = _clock();
      _forecast = Forecast.fromJson(data, now);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonEncode({'at': now.toIso8601String(), 'data': data}));
      _loading = false;
      notifyListeners();
    } on WeatherException catch (e) {
      _fail(_keyFor(e)); // se conserva el último pronóstico
    } on FormatException {
      _fail('weather.error.format');
    }
  }

  /// Borra la ubicación y el pronóstico guardados en el teléfono.
  Future<void> clear() async {
    _place = null;
    _forecast = null;
    _errorKey = null;
    _canOpenSettings = false;
    _results = const [];
    _loading = false;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_placeKey);
    await prefs.remove(_cacheKey);
  }

  static String _keyFor(WeatherException e) => switch (e.error) {
        WeatherError.network => 'weather.error.network',
        WeatherError.server => 'weather.error.server',
        WeatherError.format => 'weather.error.format',
      };

  static Object? _decode(String? raw) {
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  void _start() {
    _loading = true;
    _errorKey = null;
    _canOpenSettings = false;
    notifyListeners();
  }

  void _fail(String key) {
    _loading = false;
    _errorKey = key;
    notifyListeners();
  }
}
