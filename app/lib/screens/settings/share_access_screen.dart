import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/tr.dart';
import '../../providers/access_provider.dart';
import '../../theme/app_theme.dart';

/// Compartir acceso (Sprint 10, HU-17): invitar por correo, lista de personas
/// con acceso, revocar, e invitaciones que recibí.
class ShareAccessScreen extends StatefulWidget {
  const ShareAccessScreen({super.key});

  @override
  State<ShareAccessScreen> createState() => _ShareAccessScreenState();
}

class _ShareAccessScreenState extends State<ShareAccessScreen> {
  final _email = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Convierte el código de error del provider en un texto del idioma elegido.
  String _inviteError(String code) {
    switch (code) {
      case 'invalid':
        return context.trRead('share.invalidEmail');
      case 'self':
        return context.trRead('share.selfInvite');
      case 'limit':
        return context.trRead('share.limit', {'max': '${AccessProvider.maxGuests}'});
      case 'duplicate':
        return context.trRead('share.duplicate');
      default:
        return context.trRead('backup.failed');
    }
  }

  Future<void> _invite() async {
    final address = _email.text.trim();
    final sent = context.trRead('share.sent', {'email': address});
    setState(() => _busy = true);
    final error = await context.read<AccessProvider>().invite(address);
    if (!mounted) return;
    setState(() => _busy = false);
    if (error == null) {
      _email.clear();
      _snack(sent);
    } else {
      _snack(_inviteError(error));
    }
  }

  Future<void> _revoke(ShareInvite guest) async {
    final access = context.read<AccessProvider>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.colors.bgCard,
        title: Text(ctx.tr('share.revokeTitle')),
        content: Text(ctx.tr('share.revokeBody', {'email': guest.email}),
            style: TextStyle(color: context.colors.textSecondary, height: 1.4)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('reports.cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.tr('share.revoke'), style: TextStyle(color: context.colors.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final result = await access.revoke(guest.email);
    if (!mounted) return;
    if (result == 'rotate') _snack(context.trRead('share.rotateFailed'));
    if (result == 'failed') _snack(context.trRead('backup.failed'));
  }

  Future<void> _sendVerification() async {
    final access = context.read<AccessProvider>();
    final sent = await access.sendVerificationEmail();
    if (!mounted) return;
    _snack(context.trRead(sent ? 'share.verificationSent' : 'backup.failed'));
  }

  Future<void> _rotate() async {
    final ok = await context.read<AccessProvider>().rotateKey();
    if (mounted) _snack(context.trRead(ok ? 'share.rotated' : 'share.rotateFailed'));
  }

  Future<void> _accept(ShareInvite invite) async {
    final error = await context.read<AccessProvider>().accept(invite);
    if (!mounted || error == null) return;
    _snack(error == 'verify' ? context.trRead('share.verifyEmail') : context.trRead('backup.failed'));
  }

  @override
  Widget build(BuildContext context) {
    final access = context.watch<AccessProvider>();

    return Scaffold(
      backgroundColor: context.colors.bgPrimary,
      appBar: AppBar(backgroundColor: context.colors.bgPrimary, title: Text(context.tr('share.title'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          if (access.signedIn && !access.emailVerified)
            Container(
              margin: const EdgeInsets.only(bottom: 20),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.colors.warning.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.colors.warning.withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr('share.verifyCard'),
                      style: TextStyle(color: context.colors.textSecondary, fontSize: 13, height: 1.4)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(onPressed: _sendVerification, child: Text(context.tr('share.sendVerification'))),
                      TextButton(onPressed: access.refreshVerification, child: Text(context.tr('share.verifiedCheck'))),
                    ],
                  ),
                ],
              ),
            ),
          if (access.isGuest) _GuestCard(access: access),
          if (access.invitations.isNotEmpty) ...[
            _Label(context.tr('share.invitations')),
            for (final i in access.invitations)
              _Tile(
                title: context.tr('share.invitedBy', {'owner': i.ownerName.isEmpty ? i.ownerUid : i.ownerName}),
                trailing: TextButton(onPressed: () => _accept(i), child: Text(context.tr('share.accept'))),
              ),
            const SizedBox(height: 20),
          ],
          Text(context.tr('share.intro'),
              style: TextStyle(color: context.colors.textSecondary, fontSize: 13, height: 1.5)),
          const SizedBox(height: 16),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(labelText: context.tr('share.email')),
          ),
          const SizedBox(height: 12),
          // sin un correo escrito no hay nada que enviar
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _email,
            builder: (context, value, _) => ElevatedButton.icon(
              onPressed: _busy || !access.signedIn || value.text.trim().isEmpty ? null : _invite,
              icon: const Icon(Icons.send_rounded),
              label: Text(context.tr('share.send')),
            ),
          ),
          const SizedBox(height: 28),
          _Label(context.tr('share.users')),
          if (access.guests.isEmpty)
            Text(context.tr('share.none'), style: TextStyle(color: context.colors.textMuted, fontSize: 13))
          else
            for (final g in access.guests)
              _Tile(
                title: g.email,
                subtitle: context.tr(g.status == ShareStatus.active ? 'share.active' : 'share.pending'),
                trailing: TextButton(
                  onPressed: () => _revoke(g),
                  child: Text(context.tr('share.revoke'), style: TextStyle(color: context.colors.danger)),
                ),
              ),
          const SizedBox(height: 24),
          Text(context.tr('share.rotateHelp'),
              style: TextStyle(color: context.colors.textMuted, fontSize: 12, height: 1.4)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: access.signedIn && !access.isGuest ? _rotate : null,
            icon: const Icon(Icons.vpn_key_rounded),
            label: Text(context.tr('share.rotate')),
          ),
        ],
      ),
    );
  }
}

class _GuestCard extends StatelessWidget {
  final AccessProvider access;
  const _GuestCard({required this.access});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 20),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.colors.primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.colors.primary.withValues(alpha: 0.5)),
        ),
        child: Row(
          children: [
            Icon(Icons.group_rounded, color: context.colors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(context.tr('share.guestMode', {'owner': access.controlOwnerName}),
                  style: TextStyle(color: context.colors.textPrimary, fontWeight: FontWeight.w600)),
            ),
            TextButton(onPressed: access.leave, child: Text(context.tr('share.leave'))),
          ],
        ),
      );
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text,
            style: TextStyle(
                color: context.colors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8)),
      );
}

class _Tile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget trailing;
  const _Tile({required this.title, this.subtitle, required this.trailing});

  @override
  Widget build(BuildContext context) => Container(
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
                  Text(title, style: TextStyle(color: context.colors.textPrimary, fontWeight: FontWeight.w600)),
                  if (subtitle != null)
                    Text(subtitle!, style: TextStyle(color: context.colors.textSecondary, fontSize: 12)),
                ],
              ),
            ),
            trailing,
          ],
        ),
      );
}
