import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'app_colors.dart';

/// Superficies de cristal de AquaControl: relleno translúcido y borde fino (sin
/// sombra: una sombra se transparentaría a través del relleno). El desenfoque real (BackdropFilter) solo
/// se usa en la barra de abajo, que es lo que se ve pasar por debajo; en las
/// tarjetas bastaría para nada y costaría rendimiento en cada cuadro.
class GlassStyle {
  const GlassStyle._();

  /// Decoración de una superficie de cristal.
  static BoxDecoration decoration(AppColors c,
      {double radius = 24, Color? borderColor, double borderWidth = 1}) {
    return BoxDecoration(
      color: c.glass,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor ?? c.glassEdge, width: borderWidth),
    );
  }
}

/// Tarjeta de cristal. `underlay` se pinta detrás del contenido (por ejemplo el
/// degradado verde de una zona regando).
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double radius;
  final Color? borderColor;
  final Widget? underlay;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = EdgeInsets.zero,
    this.radius = 24,
    this.borderColor,
    this.underlay,
  });

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).extension<AppColors>() ?? AppColors.dark;
    return Container(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      decoration: GlassStyle.decoration(c, radius: radius, borderColor: borderColor),
      child: Stack(
        children: [
          if (underlay != null) Positioned.fill(child: underlay!),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// Fondo de las pantallas principales: el color base con tres resplandores
/// suaves (azul, cian y ámbar) que dan algo que el cristal pueda difuminar.
class AmbientBackground extends StatelessWidget {
  final Widget child;
  const AmbientBackground({super.key, required this.child});

  Widget _glow(Color color, double size, {double? left, double? right, double? top, double? bottom}) {
    return Positioned(
      left: left,
      right: right,
      top: top,
      bottom: bottom,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withAlpha(0)]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).extension<AppColors>() ?? AppColors.dark;
    return ColoredBox(
      color: c.bgPrimary,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: IgnorePointer(
              child: Stack(
                children: [
                  _glow(c.glowA, 440, left: -140, top: -90),
                  _glow(c.glowB, 440, right: -170, top: 250),
                  _glow(c.glowC, 380, left: -100, bottom: -110),
                ],
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Fondo translúcido con desenfoque, para la barra de abajo.
class GlassBlur extends StatelessWidget {
  final Widget child;
  final double radius;
  final double sigma;
  const GlassBlur({super.key, required this.child, this.radius = 34, this.sigma = 24});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).extension<AppColors>() ?? AppColors.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.glassNav,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: c.glassEdge),
          ),
          child: child,
        ),
      ),
    );
  }
}
