import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/tr.dart';
import '../../models/backup.dart';
import '../../providers/backup_provider.dart';
import '../../theme/app_theme.dart';

/// Respaldo y restauración (Sprint 10, HU-19): fecha del último respaldo,
/// "Respaldar ahora" y restauración con vista previa y confirmación.
class BackupScreen extends StatelessWidget {
  const BackupScreen({super.key});

  static String when(DateTime? date) {
    if (date == null) return '—';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year} · ${two(date.hour)}:${two(date.minute)}';
  }

  Future<void> _create(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = context.trRead('backup.saved');
    final failed = context.trRead('backup.failed');
    final error = await context.read<BackupProvider>().create();
    messenger.showSnackBar(SnackBar(content: Text(error == null ? saved : failed)));
  }

  Future<void> _restore(BuildContext context, AquaBackup backup) async {
    final provider = context.read<BackupProvider>();
    final plan = provider.plan(backup);
    final messenger = ScaffoldMessenger.of(context);
    final done = context.trRead('backup.restored');
    final failed = context.trRead('backup.failed');

    // Siempre se muestra qué se reemplaza y se pide confirmación
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.colors.bgCard,
        title: Text(ctx.tr('backup.confirmTitle')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(when(backup.createdAt), style: TextStyle(color: context.colors.textSecondary)),
            const SizedBox(height: 12),
            Text(ctx.tr('backup.willReplace'), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('• ${ctx.tr('backup.schedules', {'n': '${plan.schedulesReplaced}'})}'),
            Text('• ${ctx.tr('backup.zones', {'n': '${plan.zonesReplaced}'})}'),
            if (plan.schedulesKept > 0) ...[
              const SizedBox(height: 10),
              Text(ctx.tr('backup.keeps'), style: TextStyle(color: context.colors.textSecondary, fontSize: 12)),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('reports.cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('backup.restore'))),
        ],
      ),
    );
    if (ok != true) return;
    final error = await provider.restore(backup);
    messenger.showSnackBar(SnackBar(content: Text(error == null ? done : failed)));
  }

  @override
  Widget build(BuildContext context) {
    final backups = context.watch<BackupProvider>();

    return Scaffold(
      backgroundColor: context.colors.bgPrimary,
      appBar: AppBar(backgroundColor: context.colors.bgPrimary, title: Text(context.tr('backup.title'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: context.colors.bgCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.colors.divider),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.tr('backup.last'), style: TextStyle(color: context.colors.textSecondary, fontSize: 12)),
                const SizedBox(height: 4),
                Text(
                  backups.last == null ? context.tr('backup.never') : when(backups.last!.createdAt),
                  style: TextStyle(color: context.colors.textPrimary, fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: backups.busy ? null : () => _create(context),
                  icon: backups.busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.backup_rounded),
                  label: Text(context.tr('backup.now')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(context.tr('backup.list'),
              style: TextStyle(
                  color: context.colors.textSecondary, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
          const SizedBox(height: 10),
          for (final b in backups.backups)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              decoration: BoxDecoration(
                color: context.colors.bgCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.colors.divider),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(when(b.createdAt),
                            style: TextStyle(color: context.colors.textPrimary, fontWeight: FontWeight.w600)),
                        Text(
                          '${context.tr('backup.schedules', {'n': '${b.schedules.length}'})}'
                          ' · ${context.tr('backup.zones', {'n': '${b.zones.length}'})}',
                          style: TextStyle(color: context.colors.textSecondary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: backups.busy ? null : () => _restore(context, b),
                    child: Text(context.tr('backup.restore')),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
