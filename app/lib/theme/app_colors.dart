import 'package:flutter/material.dart';

/// Colores de AquaControl por modo ("La franja del día").
///
/// Los colores tienen significado: azul = agua (y zona 1), verde = zona 2 y
/// "todo bien", café = suelo. Todos los textos superan 4.5:1 de contraste sobre
/// el fondo y las superficies (lo verifica una prueba).
class AppColors extends ThemeExtension<AppColors> {
  final Brightness brightness;
  final Color bgPrimary; // fondo de las pantallas
  final Color bgSecondary;
  final Color bgCard; // superficies
  final Color bgCardLight; // superficie hundida (selectores, pistas)
  final Color primary; // agua: acciones y zona 1
  final Color primaryDark;
  final Color accent;
  final Color success; // hoja: zona 2 y estados correctos
  final Color successDark;
  final Color danger;
  final Color warning;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color divider;
  final Color navBg;
  final Color soil; // tierra: humedad del suelo
  final Color onPrimary; // texto sobre el color de agua
  final Color waterFill; // relleno de agua de una zona regando

  const AppColors({
    required this.brightness,
    required this.bgPrimary,
    required this.bgSecondary,
    required this.bgCard,
    required this.bgCardLight,
    required this.primary,
    required this.primaryDark,
    required this.accent,
    required this.success,
    required this.successDark,
    required this.danger,
    required this.warning,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.divider,
    required this.navBg,
    required this.soil,
    required this.onPrimary,
    required this.waterFill,
  });

  /// "Día": para leer en el jardín a pleno sol.
  static const light = AppColors(
    brightness: Brightness.light,
    bgPrimary: Color(0xFFEEF4F2),
    bgSecondary: Color(0xFFE5EFEC),
    bgCard: Color(0xFFFFFFFF),
    bgCardLight: Color(0xFFDDE9E5),
    primary: Color(0xFF0A6596),
    primaryDark: Color(0xFF08507A),
    accent: Color(0xFF14666E),
    success: Color(0xFF2F6B41),
    successDark: Color(0xFF245332),
    danger: Color(0xFFB3261E),
    warning: Color(0xFF855400),
    textPrimary: Color(0xFF10302B),
    textSecondary: Color(0xFF45605A),
    textMuted: Color(0xFF516963),
    divider: Color(0xFFCFDDD8),
    navBg: Color(0xFFFFFFFF),
    soil: Color(0xFF855332),
    onPrimary: Color(0xFFFFFFFF),
    waterFill: Color(0xFFD3E9F5),
  );

  /// "Noche": verde bosque.
  static const dark = AppColors(
    brightness: Brightness.dark,
    bgPrimary: Color(0xFF0E211E),
    bgSecondary: Color(0xFF122824),
    bgCard: Color(0xFF17312C),
    bgCardLight: Color(0xFF214039),
    primary: Color(0xFF6CC2EE),
    primaryDark: Color(0xFF45A8DA),
    accent: Color(0xFF7FD1C9),
    success: Color(0xFF8CCB9B),
    successDark: Color(0xFF6DB382),
    danger: Color(0xFFFF9A90),
    warning: Color(0xFFF2C46D),
    textPrimary: Color(0xFFE9F3F0),
    textSecondary: Color(0xFFB4CBC5),
    textMuted: Color(0xFF9DB7B0),
    divider: Color(0xFF2A4A44),
    navBg: Color(0xFF17312C),
    soil: Color(0xFFD6A47D),
    onPrimary: Color(0xFF06283A),
    waterFill: Color(0xFF12455A),
  );

  /// Color de cada zona en la franja del día, las tarjetas y las gráficas.
  Color zone(int id) => id == 1 ? primary : success;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      brightness: t < 0.5 ? brightness : other.brightness,
      bgPrimary: mix(bgPrimary, other.bgPrimary),
      bgSecondary: mix(bgSecondary, other.bgSecondary),
      bgCard: mix(bgCard, other.bgCard),
      bgCardLight: mix(bgCardLight, other.bgCardLight),
      primary: mix(primary, other.primary),
      primaryDark: mix(primaryDark, other.primaryDark),
      accent: mix(accent, other.accent),
      success: mix(success, other.success),
      successDark: mix(successDark, other.successDark),
      danger: mix(danger, other.danger),
      warning: mix(warning, other.warning),
      textPrimary: mix(textPrimary, other.textPrimary),
      textSecondary: mix(textSecondary, other.textSecondary),
      textMuted: mix(textMuted, other.textMuted),
      divider: mix(divider, other.divider),
      navBg: mix(navBg, other.navBg),
      soil: mix(soil, other.soil),
      onPrimary: mix(onPrimary, other.onPrimary),
      waterFill: mix(waterFill, other.waterFill),
    );
  }
}

extension AppColorsContext on BuildContext {
  /// Colores del modo actual. Sin tema de AquaControl (pruebas) usa el oscuro.
  AppColors get colors => Theme.of(this).extension<AppColors>() ?? AppColors.dark;
}
