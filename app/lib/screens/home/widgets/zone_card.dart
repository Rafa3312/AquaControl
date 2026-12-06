import 'package:flutter/material.dart';
import '../../../theme/app_theme.dart';

/// Tarjeta de una zona: estado grande, iconos de lo que tiene activo y un botón
/// redondo para regar o detener sin entrar a ningún menú. Mientras riega, la
/// tarjeta se va llenando de agua.
class ZoneCard extends StatelessWidget {
  final int zone;
  final String name;
  final bool selected;
  final bool active;

  /// Riego de una programación en curso: el botón queda bloqueado.
  final bool scheduledRun;
  final bool fault;
  final String elapsed;
  final String? stopAt;

  /// Avance 0–1 del riego (null = sin hora de fin conocida).
  final double? progress;

  /// "Hoy 18:30, 8 min" o null si no hay programación activa.
  final String? nextRun;
  final bool smart;

  final VoidCallback onSelect;
  final VoidCallback onToggle;
  final VoidCallback onMore;

  const ZoneCard({
    super.key,
    required this.zone,
    required this.name,
    required this.selected,
    required this.active,
    required this.scheduledRun,
    required this.fault,
    required this.elapsed,
    required this.stopAt,
    required this.progress,
    required this.nextRun,
    required this.smart,
    required this.onSelect,
    required this.onToggle,
    required this.onMore,
  });

  String get _headline {
    if (active) return 'Regando $elapsed';
    if (fault) return 'Falla en la válvula';
    return 'Sin regar';
  }

  String get _detail {
    if (active) {
      final until = stopAt == null ? 'Hasta que la detengas' : 'Termina a las $stopAt';
      return scheduledRun ? 'Programado. $until' : until;
    }
    return nextRun == null ? 'Sin programación activa' : 'Próximo: $nextRun';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = c.zone(zone);
    // el botón no detiene un riego programado (regla que ya tenía la app)
    final locked = active && scheduledRun;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: selected ? color : c.bgCard, width: 2),
      ),
      child: Stack(
        children: [
          if (active)
            Positioned.fill(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  widthFactor: 1,
                  heightFactor: (progress ?? 0.35).clamp(0.08, 1.0),
                  child: ColoredBox(color: c.waterFill),
                ),
              ),
            ),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onSelect,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 14, 16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: c.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
                        ),
                        if (smart)
                          Tooltip(
                            message: 'Riego inteligente activado',
                            child: Icon(Icons.eco_rounded, color: c.success, size: 20),
                          ),
                        if (nextRun != null)
                          Padding(
                            padding: const EdgeInsets.only(left: 10),
                            child: Tooltip(
                              message: 'Con programación activa',
                              child: Icon(Icons.schedule_rounded, color: c.textSecondary, size: 20),
                            ),
                          ),
                        IconButton(
                          tooltip: 'Opciones de $name',
                          onPressed: onMore,
                          icon: Icon(Icons.more_horiz_rounded, color: c.textSecondary),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(_headline,
                                    style: AppTheme.display(active ? 32 : 28,
                                        color: fault && !active ? c.danger : c.textPrimary)),
                              ),
                              const SizedBox(height: 4),
                              Text(_detail,
                                  style: TextStyle(color: c.textSecondary, fontSize: 14)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Semantics(
                          button: true,
                          label: locked
                              ? 'Riego programado en curso en $name'
                              : active
                                  ? 'Detener riego de $name'
                                  : 'Regar $name ahora',
                          child: SizedBox(
                            width: 64,
                            height: 64,
                            child: Material(
                              key: ValueKey('zone-toggle-$zone'),
                              color: locked ? c.bgCardLight : (active ? c.primary : c.bgPrimary),
                              shape: CircleBorder(
                                  side: BorderSide(color: locked ? c.divider : c.primary, width: 2)),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: locked ? null : onToggle,
                                child: Icon(
                                  locked
                                      ? Icons.lock_clock_rounded
                                      : active
                                          ? Icons.stop_rounded
                                          : Icons.water_drop_rounded,
                                  size: 30,
                                  color: locked ? c.textMuted : (active ? c.onPrimary : c.primary),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
