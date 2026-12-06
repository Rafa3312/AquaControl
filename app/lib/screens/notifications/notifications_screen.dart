import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/irrigation_notification.dart';
import '../../providers/notification_provider.dart';
import 'alert_detail_screen.dart';
import '../../theme/app_theme.dart';

/// Pantalla "Notificaciones": activar avisos con consentimiento y ver el
/// historial de inicio, fin y falla del riego por zona.
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final notif = context.watch<NotificationProvider>();

    return Scaffold(
      backgroundColor: context.colors.bgPrimary,
      appBar: AppBar(
        backgroundColor: context.colors.bgPrimary,
        title: const Text('Notificaciones'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          _ConsentCard(notif: notif),
          const SizedBox(height: 24),
          Text(
            'AVISOS RECIENTES',
            style: TextStyle(
              color: context.colors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 12),
          if (notif.items.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text(
                  'Aún no hay avisos. Aparecerán aquí cuando una zona\ninicie, termine o falle.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.colors.textMuted, fontSize: 13, height: 1.5),
                ),
              ),
            )
          else
            for (final n in notif.items)
              Dismissible(
                key: ValueKey(n.id),
                direction: DismissDirection.endToStart,
                onDismissed: (_) => notif.remove(n.id),
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  child: Icon(Icons.delete_outline_rounded, color: context.colors.danger),
                ),
                child: _NotificationTile(item: n),
              ),
        ],
      ),
    );
  }
}

class _ConsentCard extends StatelessWidget {
  final NotificationProvider notif;
  const _ConsentCard({required this.notif});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.colors.bgCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                notif.enabled
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_off_outlined,
                color: notif.enabled ? context.colors.primary : context.colors.textMuted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Avisos en este teléfono',
                  style: TextStyle(
                      color: context.colors.textPrimary, fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              if (notif.busy)
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2, color: context.colors.primary),
                )
              else
                Switch(
                  value: notif.enabled,
                  activeColor: context.colors.primary,
                  onChanged: notif.supported ? (on) => _toggle(context, on) : null,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            notif.supported
                ? 'Te avisamos cuando el riego de una zona inicia, termina o falla, '
                    'aunque la app esté cerrada.'
                : 'Las notificaciones push en iOS aún no están disponibles: requieren una '
                    'clave APNs de Apple Developer. Puedes consultar los avisos en esta lista.',
            style: TextStyle(color: context.colors.textSecondary, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }

  Future<void> _toggle(BuildContext context, bool on) async {
    final provider = context.read<NotificationProvider>();
    if (!on) {
      await provider.disable();
      return;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.colors.bgCard,
        title: Text('Activar notificaciones',
            style: TextStyle(color: context.colors.textPrimary)),
        content: Text(
          'Para enviarte los avisos guardaremos un identificador de este teléfono '
          '(token de notificaciones) en tu cuenta. Solo se usa para avisarte del '
          'riego de tus zonas y puedes desactivarlo cuando quieras; al hacerlo, '
          'el identificador se elimina.',
          style: TextStyle(color: context.colors.textSecondary, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Ahora no', style: TextStyle(color: context.colors.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Acepto'),
          ),
        ],
      ),
    );
    if (accepted != true) return;
    final error = await provider.enable();
    if (error != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
  }
}

class _NotificationTile extends StatelessWidget {
  final IrrigationNotification item;
  const _NotificationTile({required this.item});

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (item.kind) {
      NotificationKind.fail  => (Icons.warning_amber_rounded, context.colors.danger),
      NotificationKind.end   => (Icons.check_circle_outline_rounded, context.colors.primary),
      NotificationKind.start => (Icons.water_drop_rounded, context.colors.success),
      NotificationKind.skip  => (Icons.grass_rounded, context.colors.accent),
      NotificationKind.reduce => (Icons.opacity_rounded, context.colors.warning),
      NotificationKind.sensor => (Icons.sensors_off_rounded, context.colors.danger),
      NotificationKind.postpone => (Icons.umbrella_rounded, context.colors.accent),
      NotificationKind.cancel => (Icons.block_rounded, context.colors.warning),
      NotificationKind.rainSensor => (Icons.sensors_off_rounded, context.colors.danger),
      NotificationKind.offline => (Icons.wifi_off_rounded, context.colors.danger),
      NotificationKind.online => (Icons.wifi_rounded, context.colors.success),
    };

    final highlight = item.needsAttention;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: item.isFailure
          ? () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => AlertDetailScreen(notificationId: item.id)),
              )
          : null,
      child: Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: highlight ? context.colors.danger.withValues(alpha: 0.10) : context.colors.bgCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlight ? context.colors.danger.withValues(alpha: 0.5) : context.colors.divider,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title,
                    style: TextStyle(
                        color: highlight ? context.colors.danger : context.colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14)),
                if (item.body.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(item.body,
                      style: TextStyle(color: context.colors.textSecondary, fontSize: 12)),
                ],
                const SizedBox(height: 6),
                Text(
                  '${item.manual ? 'Manual' : 'Programado'} · ${_when(item.createdAt)}'
                  '${item.isFailure ? (item.resolved ? ' · Resuelta' : ' · Toca para ver qué hacer') : ''}',
                  style: TextStyle(color: context.colors.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }

  static String _when(DateTime? date) {
    if (date == null) return 'ahora';
    final d = DateTime.now().difference(date);
    if (d.inMinutes < 1) return 'hace un momento';
    if (d.inMinutes < 60) return 'hace ${d.inMinutes} min';
    if (d.inHours < 24) return 'hace ${d.inHours} h';
    final dd = date.day.toString().padLeft(2, '0');
    final mm = date.month.toString().padLeft(2, '0');
    final hh = date.hour.toString().padLeft(2, '0');
    final mi = date.minute.toString().padLeft(2, '0');
    return '$dd/$mm $hh:$mi';
  }
}
