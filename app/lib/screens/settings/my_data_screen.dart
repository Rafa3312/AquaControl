import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/tr.dart';
import '../../providers/auth_provider.dart';
import '../../providers/history_provider.dart';
import '../../services/account_service.dart';
import '../../theme/app_theme.dart';

/// Mis datos (Sprint 10, HU-15): consultar lo que se guarda de la cuenta,
/// corregir el nombre y eliminar la cuenta con todos sus datos.
class MyDataScreen extends StatefulWidget {
  const MyDataScreen({super.key});

  @override
  State<MyDataScreen> createState() => _MyDataScreenState();
}

class _MyDataScreenState extends State<MyDataScreen> {
  final _service = AccountService(
    updateName: (name) async {
      await FirebaseAuth.instance.currentUser?.updateDisplayName(name);
      await FirebaseAuth.instance.currentUser?.reload();
    },
    deleteAuthUser: () async => FirebaseAuth.instance.currentUser?.delete(),
  );
  late final Future<AccountSummary> _summary;
  String? _uid;

  @override
  void initState() {
    super.initState();
    _uid = FirebaseAuth.instance.currentUser?.uid;
    _summary = _uid == null ? Future.value(const AccountSummary()) : _service.summary(_uid!);
  }

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _editName(AuthProvider auth) async {
    final controller = TextEditingController(text: auth.userName ?? '');
    final saved = context.trRead('mydata.saved');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.colors.bgCard,
        title: Text(ctx.tr('mydata.edit')),
        content: TextField(controller: controller, decoration: InputDecoration(labelText: ctx.tr('mydata.name'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('reports.cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, controller.text), child: Text(ctx.tr('reports.save'))),
        ],
      ),
    );
    controller.dispose();
    if (name == null) return;
    final error = await _service.updateName(name);
    if (!mounted) return;
    _snack(error ?? saved);
    if (error == null) setState(() {});
  }

  Future<void> _delete() async {
    final uid = _uid;
    if (uid == null) return;
    final deleted = context.trRead('mydata.deleted');
    final reauth = context.trRead('mydata.reauth');
    final failed = context.trRead('backup.failed');
    final history = context.read<HistoryProvider>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.colors.bgCard,
        title: Text(ctx.tr('mydata.deleteTitle')),
        content: Text(ctx.tr('mydata.deleteBody'),
            style: TextStyle(color: context.colors.textSecondary, height: 1.4)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('reports.cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.tr('mydata.deleteConfirm'), style: TextStyle(color: context.colors.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await history.clearLocal(); // también el historial guardado en este teléfono
    final result = await _service.deleteAll(uid);
    if (!mounted) return;
    if (result == null) {
      _snack(deleted);
      Navigator.of(context).popUntil((r) => r.isFirst);
    } else {
      _snack(result == 'reauth' ? reauth : failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    return Scaffold(
      backgroundColor: context.colors.bgPrimary,
      appBar: AppBar(backgroundColor: context.colors.bgPrimary, title: Text(context.tr('mydata.title'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          _Row(context.tr('mydata.name'), auth.userName ?? '—'),
          _Row(context.tr('mydata.email'), auth.userEmail ?? '—'),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _editName(auth),
            icon: const Icon(Icons.edit_rounded),
            label: Text(context.tr('mydata.edit')),
          ),
          const SizedBox(height: 28),
          Text(context.tr('mydata.summary'),
              style: TextStyle(
                  color: context.colors.textSecondary, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
          const SizedBox(height: 10),
          FutureBuilder<AccountSummary>(
            future: _summary,
            builder: (context, snap) {
              final s = snap.data;
              if (s == null) return const Center(child: CircularProgressIndicator());
              String n(int v) => v == AccountSummary.unknown ? '—' : '$v';
              final partial = [s.zones, s.notifications, s.historyRecords, s.dailySummaries, s.backups, s.sharedAccess]
                  .contains(AccountSummary.unknown);
              return Column(
                children: [
                  _Row('Zonas / Zones', n(s.zones)),
                  _Row('Avisos / Notifications', n(s.notifications)),
                  _Row('Historial / History', n(s.historyRecords)),
                  _Row('Resúmenes / Daily', n(s.dailySummaries)),
                  _Row('Respaldos / Backups', n(s.backups)),
                  _Row('Accesos / Shared', n(s.sharedAccess)),
                  if (partial)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(context.tr('mydata.partial'),
                          style: TextStyle(color: context.colors.textMuted, fontSize: 12, height: 1.4)),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 32),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: context.colors.danger),
            onPressed: _delete,
            icon: const Icon(Icons.delete_forever_rounded),
            label: Text(context.tr('mydata.delete')),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  const _Row(this.label, this.value);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(child: Text(label, style: TextStyle(color: context.colors.textSecondary))),
            Text(value, style: TextStyle(color: context.colors.textPrimary, fontWeight: FontWeight.w600)),
          ],
        ),
      );
}
