import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import '../providers/preferences_provider.dart';

/// context.tr('clave') — texto en el idioma elegido; la pantalla se reconstruye
/// al cambiar de idioma. Solo dentro de `build`.
///
/// context.trRead('clave') — lo mismo sin observar el cambio de idioma: para
/// manejadores de eventos (onPressed, después de un await), donde Provider
/// no permite `watch`.
extension TrContext on BuildContext {
  String tr(String key, [Map<String, String> params = const {}]) =>
      watch<PreferencesProvider>().tr(key, params);

  String trRead(String key, [Map<String, String> params = const {}]) =>
      read<PreferencesProvider>().tr(key, params);
}
