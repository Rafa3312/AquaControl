import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/alert_catalog.dart';
import '../../models/irrigation_notification.dart';
import '../../providers/notification_provider.dart';
import '../../theme/app_theme.dart';

/// "Detalle de alerta" (Sprint 9, HU-12): tipo de falla, severidad, hora,
/// recomendación y el botón "Marcar como resuelta".
class AlertDetailScreen extends StatelessWidget {
  final String notificationId;
  const AlertDetailScreen({super.key, required this.notificationId});

  @override
  Widget build(BuildContext context) {
    final notif = context.watch<NotificationProvider>();
    final item = notif.items.where((n) => n.id == notificationId).firstOrNull;

    return Scaffold(
      backgroundColor: AppTheme.bgPrimary,
      appBar: AppBar(backgroundColor: AppTheme.bgPrimary, title: const Text('Detalle de alerta')),
      body: item == null
          ? const Center(
              child: Text('Esta alerta ya no está disponible.',
                  style: TextStyle(color: AppTheme.textMuted)))
          : _Detail(item: item),
    );
  }
}

class _Detail extends StatelessWidget {
  final IrrigationNotification item;
  const _Detail({required this.item});

  Color get _levelColor => switch (item.level) {
        AlertLevel.critical => AppTheme.danger,
        AlertLevel.warning => AppTheme.warning,
        AlertLevel.info => AppTheme.primary,
      };

  @override
  Widget build(BuildContext context) {
    final info = AlertCatalog.of(item.kind);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: _levelColor.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _levelColor.withValues(alpha: 0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: _levelColor,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      AlertCatalog.levelLabel(item.level),
                      style: const TextStyle(
                          color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const Spacer(),
                  if (item.resolved)
                    const Row(
                      children: [
                        Icon(Icons.check_circle_rounded, color: AppTheme.success, size: 18),
                        SizedBox(width: 6),
                        Text('Resuelta',
                            style: TextStyle(
                                color: AppTheme.success, fontSize: 12, fontWeight: FontWeight.w700)),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                info?.name ?? item.title,
                style: const TextStyle(
                    color: AppTheme.textPrimary, fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                '${item.kind == NotificationKind.fail || item.kind == NotificationKind.sensor ? '${item.zoneName} · ' : ''}'
                '${formatWhen(item.createdAt)}',
                style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
        if (info != null) ...[
          const SizedBox(height: 20),
          const _Heading('QUÉ PASÓ'),
          const SizedBox(height: 8),
          Text(info.whatHappened,
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 14, height: 1.5)),
          const SizedBox(height: 20),
          const _Heading('QUÉ HACER'),
          const SizedBox(height: 8),
          for (var i = 0; i < info.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${i + 1}. ',
                      style: const TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w700)),
                  Expanded(
                    child: Text(info.steps[i],
                        style: const TextStyle(
                            color: AppTheme.textSecondary, fontSize: 14, height: 1.4)),
                  ),
                ],
              ),
            ),
        ],
        const SizedBox(height: 24),
        if (!item.resolved)
          ElevatedButton.icon(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              final error = await context.read<NotificationProvider>().resolve(item.id);
              if (error != null) messenger.showSnackBar(SnackBar(content: Text(error)));
            },
            icon: const Icon(Icons.check_rounded),
            label: const Text('Marcar como resuelta'),
          ),
      ],
    );
  }

  /// "21/10/2026 · 06:00" o "ahora" si el aviso aún no tiene hora.
  static String formatWhen(DateTime? date) {
    if (date == null) return 'ahora';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year} · ${two(date.hour)}:${two(date.minute)}';
  }
}

class _Heading extends StatelessWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          color: AppTheme.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      );
}
