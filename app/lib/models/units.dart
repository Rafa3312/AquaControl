/// Unidades de volumen que puede elegir el usuario (Sprint 10, HU-15).
///
/// **Todo se guarda siempre en litros**; la unidad solo cambia lo que se
/// muestra y lo que se escribe. Antes se guardaba en la unidad elegida y se
/// mezclaban litros con galones: por eso las conversiones se prueban de ida y
/// vuelta.
enum VolumeUnit { liters, gallons }

class Units {
  /// Galones estadounidenses por litro: 1 gal = 3.785411784 L.
  static const double litersPerGallon = 3.785411784;

  static double fromLiters(double liters, VolumeUnit unit) =>
      unit == VolumeUnit.gallons ? liters / litersPerGallon : liters;

  static double toLiters(double value, VolumeUnit unit) =>
      unit == VolumeUnit.gallons ? value * litersPerGallon : value;

  /// "L" o "gal".
  static String symbol(VolumeUnit unit) => unit == VolumeUnit.gallons ? 'gal' : 'L';

  /// "L/min" o "gal/min".
  static String flowSymbol(VolumeUnit unit) => '${symbol(unit)}/min';

  /// "12.4 L" / "3.3 gal" (con un decimal; desde 100, entero).
  static String formatVolume(double liters, VolumeUnit unit) {
    final v = fromLiters(liters, unit);
    final text = v >= 100 ? v.round().toString() : v.toStringAsFixed(1);
    return '$text ${symbol(unit)}';
  }

  /// Caudal para mostrar en un campo de texto: "7.2" (L/min) o "1.9" (gal/min).
  static String formatFlowInput(double litersPerMin, VolumeUnit unit) {
    final v = fromLiters(litersPerMin, unit);
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
  }

  /// Lee un caudal escrito por el usuario (con punto o coma) y lo devuelve en
  /// litros por minuto; null si no es un número.
  static double? parseFlowInput(String text, VolumeUnit unit) {
    final value = double.tryParse(text.trim().replaceAll(',', '.'));
    if (value == null) return null;
    return toLiters(value, unit);
  }

  static VolumeUnit? parse(Object? name) {
    for (final u in VolumeUnit.values) {
      if (u.name == name) return u;
    }
    return null;
  }
}
