import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../providers/irrigation_provider.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/time_ago.dart';

/// Aviso del Dashboard cuando la app no se conecta al programador (Sprint 9,
/// HU-13): explica que los riegos programados siguen y muestra desde cuándo es
/// el último estado guardado.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final irr = context.watch<IrrigationProvider>();
    if (irr.deviceOnline) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.warning.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.wifi_off_rounded, color: context.colors.warning, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Sin conexión con el programador',
                    style: TextStyle(
                        color: context.colors.textPrimary, fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  irr.lastSeen == null
                      ? 'Aún no hay un estado guardado.'
                      : 'Último estado ${timeAgo(irr.lastSeen, DateTime.now())}.',
                  style: TextStyle(color: context.colors.textSecondary, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  'Los riegos programados siguen ejecutándose con el reloj del programador, '
                  'aunque no haya Internet ni la app.',
                  style: TextStyle(color: context.colors.textSecondary, fontSize: 12, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
