import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/app_strings.dart';
import '../models/units.dart';

/// Preferencias de la cuenta (Sprint 10, HU-15): idioma y unidades de agua.
/// Se guardan en el teléfono y viajan en los respaldos.
class PreferencesProvider extends ChangeNotifier {
  static const _languageKey = 'pref_language';
  static const _unitsKey = 'pref_units';
  static const _themeKey = 'pref_theme';

  AppLanguage _language = AppLanguage.es;
  VolumeUnit _units = VolumeUnit.liters;
  ThemeMode _themeMode = ThemeMode.system;
  bool _loaded = false;

  PreferencesProvider() {
    _load();
  }

  AppLanguage get language => _language;
  VolumeUnit get units => _units;

  /// Apariencia: claro, oscuro o la del teléfono (por defecto). Es propia de
  /// cada teléfono, por eso no viaja en los respaldos.
  ThemeMode get themeMode => _themeMode;
  bool get loaded => _loaded;

  /// Texto de la interfaz en el idioma elegido.
  String tr(String key, [Map<String, String> params = const {}]) =>
      AppStrings.t(_language, key, params);

  /// Volumen para mostrar (el valor siempre llega en litros).
  String volume(double liters) => Units.formatVolume(liters, _units);

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    _language = AppStrings.parse(prefs.getString(_languageKey)) ?? AppLanguage.es;
    _units = Units.parse(prefs.getString(_unitsKey)) ?? VolumeUnit.liters;
    _themeMode = ThemeMode.values.asNameMap()[prefs.getString(_themeKey)] ?? ThemeMode.system;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setLanguage(AppLanguage language) async {
    if (language == _language) return;
    _language = language;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languageKey, language.name);
  }

  Future<void> setUnits(VolumeUnit units) async {
    if (units == _units) return;
    _units = units;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_unitsKey, units.name);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeKey, mode.name);
  }

  /// Para los respaldos: {language, units}.
  Map<String, String> toMap() => {'language': _language.name, 'units': _units.name};

  /// Aplica preferencias de un respaldo; los valores desconocidos se ignoran.
  Future<void> applyMap(Map<String, dynamic>? map) async {
    if (map == null) return;
    final language = AppStrings.parse(map['language']);
    final units = Units.parse(map['units']);
    if (language != null) await setLanguage(language);
    if (units != null) await setUnits(units);
  }
}
