import 'package:flutter/material.dart';
import '../../../models/day_plan.dart';
import '../../../models/zone.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/glass.dart';

/// **La franja del día**: las 24 horas con los riegos programados de cada zona
/// y la hora actual. De un vistazo se ve qué ya regó y qué falta.
class DayStrip extends StatelessWidget {
  final List<DayRun> runs;
  final DateTime now;
  final String Function(int zone) zoneName;

  const DayStrip({super.key, required this.runs, required this.now, required this.zoneName});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final minuteNow = now.hour * 60 + now.minute;
    final pending = runs.where((r) => !r.done).length;
    final summary = runs.isEmpty
        ? 'Hoy no hay riegos programados'
        : pending == 0
            ? 'Los riegos de hoy ya pasaron'
            : '${pending == 1 ? 'Falta 1 riego' : 'Faltan $pending riegos'} hoy';

    return Semantics(
      label: '$summary. ${runs.map((r) => '${zoneName(r.zone)} a las ${r.timeLabel}').join(', ')}',
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        decoration: GlassStyle.decoration(c, radius: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(summary, style: AppTheme.display(19, color: c.textPrimary))),
                Text(DayRun.formatMinute(minuteNow),
                    style: TextStyle(color: c.textSecondary, fontSize: 14)),
              ],
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth;
                double x(int minute) => width * minute / 1440;
                const lane = 22.0;
                const gap = 8.0;
                final height = Zones.count * lane + (Zones.count - 1) * gap;

                return SizedBox(
                  height: height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (final zone in Zones.ids)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: (zone - 1) * (lane + gap),
                          height: lane,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                                color: c.bgPrimary, borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      for (final run in runs)
                        Positioned(
                          // un riego de minutos sería invisible: ancho mínimo de 10
                          left: x(run.startMinute).clamp(0.0, width - 10),
                          top: (run.zone - 1) * (lane + gap),
                          width: (width * run.durationMinutes / 1440).clamp(10.0, width),
                          height: lane,
                          child: Tooltip(
                            message: '${zoneName(run.zone)} ${run.timeLabel}',
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                // lleno = ya pasó · contorno = pendiente
                                color: run.done ? c.zone(run.zone) : c.bgCard,
                                border: Border.all(color: c.zone(run.zone), width: 2.5),
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        left: x(minuteNow).clamp(0.0, width - 2),
                        top: -4,
                        bottom: -4,
                        width: 2,
                        child: ColoredBox(color: c.textPrimary),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final label in const ['0 h', '6', '12', '18', '24 h'])
                  Text(label, style: TextStyle(color: c.textMuted, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                for (final zone in Zones.ids)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration:
                            BoxDecoration(color: c.zone(zone), borderRadius: BorderRadius.circular(3)),
                      ),
                      const SizedBox(width: 6),
                      Text(zoneName(zone), style: TextStyle(color: c.textSecondary, fontSize: 13)),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
