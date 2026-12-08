import 'package:flutter/material.dart';
import '../../../providers/irrigation_provider.dart';
import '../../../theme/app_theme.dart';
import '../../smart/smart_irrigation_screen.dart';

/// Menú "⋯" de una zona: prueba rápida y riego inteligente.
Future<void> showZoneActions(
  BuildContext context, {
  required IrrigationProvider irrigation,
  required int zone,
  required String name,
}) {
  final runtime = irrigation.zone(zone);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: context.colors.bgCard,
    builder: (sheet) {
      final c = sheet.colors;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: AppTheme.display(22, color: c.textPrimary)),
              const SizedBox(height: 16),
              Text('Prueba rápida',
                  style: TextStyle(color: c.textPrimary, fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                runtime.isActive
                    ? 'La zona ya está regando.'
                    : 'Enciende unos segundos para revisar los aspersores. Se apaga sola.',
                style: TextStyle(color: c.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final seconds in const [10, 30, 60, 120])
                    OutlinedButton(
                      onPressed: runtime.isActive
                          ? null
                          : () {
                              Navigator.pop(sheet);
                              irrigation.turnOnTest(seconds: seconds, zone: zone);
                            },
                      child: Text(seconds < 60 ? '$seconds s' : '${seconds ~/ 60} min'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.eco_rounded, color: c.success),
                title: const Text('Riego inteligente por humedad'),
                trailing: Icon(Icons.chevron_right_rounded, color: c.textMuted),
                onTap: () {
                  Navigator.pop(sheet);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SmartIrrigationScreen(zone: zone, zoneName: name),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}
