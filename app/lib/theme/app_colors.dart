import 'package:flutter/material.dart';

/// Colores de AquaControl por modo ("Cristal").
///
/// Los colores tienen significado: azul = agua (y zona 1), ámbar = zona 2,
/// verde = "todo bien" y riego en curso, café = suelo. Todos los textos superan
/// 4.5:1 de contraste sobre el fondo y las superficies (lo verifica una prueba).
class AppColors extends ThemeExtension<AppColors> {
  final Brightness brightness;
  final Color bgPrimary; // fondo de las pantallas
  final Color bgSecondary;
  final Color bgCard; // superficies
  final Color bgCardLight; // superficie hundida (selectores, pistas)
  final Color primary; // agua: acciones y zona 1
  final Color primaryDark;
  final Color accent;
  final Color zone2; // ámbar: zona 2
  final Color success; // estados correctos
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
  final Color running; // verde de "regando": degradado de la tarjeta de zona
  final Color glass; // superficie de cristal (translúcida)
  final Color glassEdge; // borde fino del cristal
  final Color glassNav; // barra de abajo
  final Color glowA; // resplandores del fondo
  final Color glowB;
  final Color glowC;

  const AppColors({
    required this.brightness,
    required this.bgPrimary,
    required this.bgSecondary,
    required this.bgCard,
    required this.bgCardLight,
    required this.primary,
    required this.primaryDark,
    required this.accent,
    required this.zone2,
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
    required this.running,
    required this.glass,
    required this.glassEdge,
    required this.glassNav,
    required this.glowA,
    required this.glowB,
    required this.glowC,
  });

  /// "Día": cristal claro para leer en el jardín a pleno sol.
  static const light = AppColors(
    brightness: Brightness.light,
    bgPrimary: Color(0xFFEEF2F8),
    bgSecondary: Color(0xFFE6ECF5),
    bgCard: Color(0xFFFAFBFE),
    bgCardLight: Color(0xFFE2E8F2),
    primary: Color(0xFF0749AD),
    primaryDark: Color(0xFF053A8C),
    accent: Color(0xFF0B6B7A),
    zone2: Color(0xFF774300),
    success: Color(0xFF157347),
    successDark: Color(0xFF0F5A37),
    danger: Color(0xFFB3261E),
    warning: Color(0xFF7A4B00),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF465268),
    textMuted: Color(0xFF55617A),
    divider: Color(0xFFD3DBE8),
    navBg: Color(0xFFFFFFFF),
    soil: Color(0xFF8A5A36),
    onPrimary: Color(0xFFFFFFFF),
    waterFill: Color(0xFFD6E4F8),
    running: Color(0xFF1FA463),
    glass: Color(0xB8FFFFFF),
    glassEdge: Color(0x338296B4),
    glassNav: Color(0xA8FFFFFF),
    glowA: Color(0x575096FF),
    glowB: Color(0x4722D3EE),
    glowC: Color(0x38FFB050),
  );

  /// "Noche": cristal oscuro, azul grafito.
  static const dark = AppColors(
    brightness: Brightness.dark,
    // textos
    textPrimary: Color(0xFFF1F5FB),
    textSecondary: Color(0xFFB4C0D3),
    textMuted: Color(0xFF9AA8BE),
    onPrimary: Color(0xFF06121F),
    // colores con significado
    primary: Color(0xFF6BB8FF),
    primaryDark: Color(0xFF4A9BE8),
    accent: Color(0xFF5CD6E6),
    zone2: Color(0xFFFFB454),
    success: Color(0xFF4ADE9B),
    successDark: Color(0xFF2FC080),
    running: Color(0xFF3DDC97),
    danger: Color(0xFFFF8A80),
    warning: Color(0xFFFFC76B),
    soil: Color(0xFFE0B089),
    waterFill: Color(0xFF173A63),
    // superficies
    bgPrimary: Color(0xFF0B0F1A),
    bgSecondary: Color(0xFF111726),
    bgCard: Color(0xFF181E2D),
    bgCardLight: Color(0xFF232B3E),
    divider: Color(0xFF283044),
    navBg: Color(0xFF161C2C),
    // cristal y resplandores
    glass: Color(0x12FFFFFF),
    glassEdge: Color(0x21FFFFFF),
    glassNav: Color(0x9E161C2C),
    glowA: Color(0x662563EB),
    glowB: Color(0x3806B6D4),
    glowC: Color(0x24FFA03C),
  );

  /// Color de cada zona en la franja del día, las tarjetas y las gráficas.
  Color zone(int id) => id == 1 ? primary : zone2;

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
      zone2: mix(zone2, other.zone2),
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
      running: mix(running, other.running),
      glass: mix(glass, other.glass),
      glassEdge: mix(glassEdge, other.glassEdge),
      glassNav: mix(glassNav, other.glassNav),
      glowA: mix(glowA, other.glowA),
      glowB: mix(glowB, other.glowB),
      glowC: mix(glowC, other.glowC),
    );
  }
}

extension AppColorsContext on BuildContext {
  /// Colores del modo actual. Sin tema de AquaControl (pruebas) usa el oscuro.
  AppColors get colors => Theme.of(this).extension<AppColors>() ?? AppColors.dark;
}
