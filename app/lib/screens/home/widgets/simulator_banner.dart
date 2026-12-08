import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../l10n/tr.dart';
import '../../../providers/device_provider.dart';
import '../../../theme/app_theme.dart';

/// Aviso visible mientras se usa el programador simulado: nadie debe creer que
/// se está regando de verdad.
class SimulatorBanner extends StatelessWidget {
  const SimulatorBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final device = context.watch<DeviceProvider>();
    if (!device.simulando) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: context.colors.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.warning.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.science_outlined, color: context.colors.warning, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(context.tr('channel.banner'),
                style: TextStyle(color: context.colors.textSecondary, fontSize: 12, height: 1.4)),
          ),
          TextButton(
            onPressed: () => device.usarSimulador(false),
            child: Text(context.tr('channel.exit'), style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
