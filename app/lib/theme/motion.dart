import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'glass.dart';

/// Curva de salida suave de todos los movimientos de la app (la misma que usa
/// el catálogo transitions.dev: arranca rápido y se asienta despacio).
const Curve kEaseOut = Cubic(0.22, 1, 0.36, 1);

/// Duración de un movimiento. Respeta "quitar animaciones" del sistema.
Duration motionDuration(BuildContext context, [int milliseconds = 320]) {
  final off = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  return off ? Duration.zero : Duration(milliseconds: milliseconds);
}

/// Pantallas lado a lado: al cambiar de pestaña la que sale se va hacia el lado
/// contrario y se desvanece, y la nueva entra desde el lado hacia donde te
/// mueves. Todas siguen vivas, así que conservan su estado (como un IndexedStack).
class TabSwitcher extends StatelessWidget {
  final int index;
  final List<Widget> children;

  /// Cuánto se desplaza la pantalla, como fracción de su ancho.
  final double shift;

  const TabSwitcher({super.key, required this.index, required this.children, this.shift = 0.12});

  @override
  Widget build(BuildContext context) {
    final duration = motionDuration(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < children.length; i++)
          AnimatedSlide(
            offset: i == index ? Offset.zero : Offset(i < index ? -shift : shift, 0),
            duration: duration,
            curve: kEaseOut,
            child: AnimatedOpacity(
              opacity: i == index ? 1 : 0,
              duration: duration,
              curve: kEaseOut,
              child: IgnorePointer(
                ignoring: i != index,
                child: ExcludeSemantics(
                  excluding: i != index,
                  child: TickerMode(enabled: i == index, child: children[i]),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Un destino de la barra de abajo.
class NavDestination {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  const NavDestination(this.icon, this.activeIcon, this.label);
}

/// Barra de abajo de cristal. Una píldora se desliza hasta la pestaña elegida,
/// como un interruptor, en lugar de cambiar de golpe.
class GlassNavBar extends StatelessWidget {
  final int index;
  final List<NavDestination> items;
  final ValueChanged<int> onChanged;

  const GlassNavBar({super.key, required this.index, required this.items, required this.onChanged});

  static const double _height = 56;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).extension<AppColors>() ?? AppColors.dark;
    final duration = motionDuration(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: GlassBlur(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: LayoutBuilder(
              builder: (context, box) {
                final slot = box.maxWidth / items.length;
                return SizedBox(
                  height: _height,
                  child: Stack(
                    children: [
                      AnimatedPositioned(
                        key: const ValueKey('nav-pill'),
                        duration: duration,
                        curve: kEaseOut,
                        left: slot * index,
                        width: slot,
                        top: 0,
                        height: _height,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: c.primary.withAlpha(c.brightness == Brightness.dark ? 46 : 34),
                            borderRadius: BorderRadius.circular(30),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (var i = 0; i < items.length; i++)
                            Expanded(child: _Item(item: items[i], selected: i == index, onTap: () => onChanged(i))),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  final NavDestination item;
  final bool selected;
  final VoidCallback onTap;
  const _Item({required this.item, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).extension<AppColors>() ?? AppColors.dark;
    final duration = motionDuration(context, 250);
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: GlassNavBar._height,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(selected ? item.activeIcon : item.icon,
                  color: selected ? c.primary : c.textSecondary, size: 22),
              const SizedBox(height: 2),
              AnimatedDefaultTextStyle(
                duration: duration,
                curve: kEaseOut,
                style: DefaultTextStyle.of(context).style.copyWith(
                  color: selected ? c.textPrimary : c.textSecondary,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
                child: Text(item.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
