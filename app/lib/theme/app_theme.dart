import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_colors.dart';

export 'app_colors.dart';

/// Temas claro y oscuro de AquaControl.
///
/// Tipografía (OFL, en assets/fonts): **Manrope**, una sola familia variable
/// para todo el texto; los títulos y números grandes solo cambian de grosor.
class AppTheme {
  static const String bodyFont = 'Manrope';
  static const String displayFont = 'Manrope';

  /// Estilo de títulos y números grandes. Manrope es una fuente variable: el
  /// grosor se pide también con su eje "wght".
  static TextStyle display(double size, {Color? color, double height = 1.1, double weight = 800}) =>
      TextStyle(
        fontFamily: displayFont,
        fontSize: size,
        height: height,
        letterSpacing: -size * 0.02,
        color: color,
        fontWeight: weight >= 700 ? FontWeight.w800 : FontWeight.w600,
        fontVariations: [FontVariation('wght', weight)],
      );

  static ThemeData get lightTheme => _build(AppColors.light);
  static ThemeData get darkTheme => _build(AppColors.dark);

  /// Iconos de las barras del sistema según el modo.
  static SystemUiOverlayStyle overlay(AppColors c) {
    final icons = c.brightness == Brightness.dark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: c.brightness,
      systemNavigationBarColor: c.bgPrimary,
      systemNavigationBarIconBrightness: icons,
    );
  }

  static ThemeData _build(AppColors c) {
    final scheme = ColorScheme.fromSeed(seedColor: c.primary, brightness: c.brightness).copyWith(
      primary: c.primary,
      onPrimary: c.onPrimary,
      secondary: c.success,
      surface: c.bgCard,
      onSurface: c.textPrimary,
      onSurfaceVariant: c.textSecondary,
      error: c.danger,
      outline: c.divider,
      secondaryContainer: c.bgCardLight,
      onSecondaryContainer: c.textPrimary,
    );

    OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: c.brightness,
      colorScheme: scheme,
      fontFamily: bodyFont,
      scaffoldBackgroundColor: c.bgPrimary,
      primaryColor: c.primary,
      extensions: [c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.bgPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: overlay(c),
        titleTextStyle: display(26, color: c.textPrimary),
        iconTheme: IconThemeData(color: c.textPrimary),
      ),
      cardTheme: CardTheme(
        color: c.bgCard,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      dialogTheme: DialogTheme(
        backgroundColor: c.bgCard,
        titleTextStyle: display(20, color: c.textPrimary),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.bgCard,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        border: border(c.divider),
        enabledBorder: border(c.divider),
        focusedBorder: border(c.primary, 2),
        errorBorder: border(c.danger),
        labelStyle: TextStyle(color: c.textSecondary, fontSize: 15),
        hintStyle: TextStyle(color: c.textMuted, fontSize: 15),
        prefixIconColor: c.textSecondary,
        suffixIconColor: c.textSecondary,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.primary,
          foregroundColor: c.onPrimary,
          // sin esto el icono sale del color del botón (primary) y no se ve
          iconColor: c.onPrimary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
          elevation: 0,
          textStyle: const TextStyle(fontFamily: bodyFont, fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.primary,
          side: BorderSide(color: c.divider, width: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          textStyle: const TextStyle(fontFamily: bodyFont, fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.primary,
          textStyle: const TextStyle(fontFamily: bodyFont, fontWeight: FontWeight.w700),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.onPrimary : c.textSecondary),
        trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.primary : c.bgCardLight),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.primary : Colors.transparent),
        checkColor: WidgetStateProperty.all(c.onPrimary),
        side: BorderSide(color: c.textSecondary, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      dividerTheme: DividerThemeData(color: c.divider, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.textPrimary,
        contentTextStyle: TextStyle(fontFamily: bodyFont, color: c.bgPrimary),
        actionTextColor: c.waterFill,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
