import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_strings.dart';
import '../../l10n/tr.dart';
import '../../models/units.dart';
import '../../providers/auth_provider.dart';
import '../../providers/device_provider.dart';
import '../../providers/preferences_provider.dart';
import '../../theme/app_theme.dart';
import '../notifications/notifications_screen.dart';
import 'backup_screen.dart';
import 'my_data_screen.dart';
import 'share_access_screen.dart';

/// Configuración de la cuenta (Sprint 10, HU-15): idioma, unidades,
/// notificaciones y accesos a compartir, respaldo y "Mis datos".
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<PreferencesProvider>();
    final auth = context.watch<AuthProvider>();
    final device = context.watch<DeviceProvider>();

    return Scaffold(
      backgroundColor: context.colors.bgPrimary,
      appBar: AppBar(backgroundColor: context.colors.bgPrimary, title: Text(context.tr('settings.title'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          _Label(context.tr('settings.account')),
          _Card(
            children: [
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: context.colors.primary,
                  child: Icon(Icons.person_rounded, color: context.colors.onPrimary),
                ),
                title: Text(auth.userName ?? '—',
                    style: TextStyle(color: context.colors.textPrimary, fontWeight: FontWeight.w700)),
                subtitle: Text(auth.userEmail ?? '',
                    style: TextStyle(color: context.colors.textSecondary, fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _Label(context.tr('settings.preferences')),
          _Card(
            children: [
              _Choice<ThemeMode>(
                title: context.tr('settings.appearance'),
                value: prefs.themeMode,
                options: {
                  ThemeMode.light: context.tr('settings.light'),
                  ThemeMode.dark: context.tr('settings.dark'),
                  ThemeMode.system: context.tr('settings.system'),
                },
                onChanged: prefs.setThemeMode,
              ),
              Divider(height: 1, color: context.colors.divider),
              _Choice<AppLanguage>(
                title: context.tr('settings.language'),
                value: prefs.language,
                options: {for (final l in AppLanguage.values) l: AppStrings.languageName(l)},
                onChanged: prefs.setLanguage,
              ),
              Divider(height: 1, color: context.colors.divider),
              _Choice<VolumeUnit>(
                title: context.tr('settings.units'),
                subtitle: context.tr('settings.unitsHelp'),
                value: prefs.units,
                options: {
                  VolumeUnit.liters: context.tr('settings.liters'),
                  VolumeUnit.gallons: context.tr('settings.gallons'),
                },
                onChanged: prefs.setUnits,
              ),
              Divider(height: 1, color: context.colors.divider),
              _Choice<bool>(
                title: context.tr('channel.title'),
                subtitle: context.tr('channel.help'),
                value: device.simulando,
                options: {
                  false: context.tr('channel.wifi'),
                  true: context.tr('channel.simulator'),
                },
                onChanged: device.usarSimulador,
              ),
              Divider(height: 1, color: context.colors.divider),
              _Link(
                icon: Icons.notifications_none_rounded,
                title: context.tr('settings.notifications'),
                subtitle: context.tr('settings.notificationsHelp'),
                page: const NotificationsScreen(),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _Card(
            children: [
              _Link(
                icon: Icons.group_add_rounded,
                title: context.tr('settings.sharing'),
                subtitle: context.tr('settings.sharingHelp'),
                page: const ShareAccessScreen(),
              ),
              Divider(height: 1, color: context.colors.divider),
              _Link(
                icon: Icons.backup_rounded,
                title: context.tr('settings.backup'),
                subtitle: context.tr('settings.backupHelp'),
                page: const BackupScreen(),
              ),
              Divider(height: 1, color: context.colors.divider),
              _Link(
                icon: Icons.badge_outlined,
                title: context.tr('settings.myData'),
                subtitle: context.tr('settings.myDataHelp'),
                page: const MyDataScreen(),
              ),
            ],
          ),
        ],
      ),
    );
  }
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

class _Card extends StatelessWidget {
  final List<Widget> children;
  const _Card({required this.children});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: context.colors.bgCard,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: context.colors.divider),
        ),
        child: Column(children: children),
      );
}

class _Link extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget page;
  const _Link({required this.icon, required this.title, required this.subtitle, required this.page});

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon, color: context.colors.primary),
        title: Text(title, style: TextStyle(color: context.colors.textPrimary, fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: TextStyle(color: context.colors.textSecondary, fontSize: 12)),
        trailing: Icon(Icons.chevron_right_rounded, color: context.colors.textMuted),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
      );
}

class _Choice<T> extends StatelessWidget {
  final String title;
  final String? subtitle;
  final T value;
  final Map<T, String> options;
  final Future<void> Function(T) onChanged;
  const _Choice({
    required this.title,
    this.subtitle,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: TextStyle(color: context.colors.textPrimary, fontWeight: FontWeight.w600)),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!, style: TextStyle(color: context.colors.textSecondary, fontSize: 12)),
            ],
            const SizedBox(height: 12),
            SegmentedButton<T>(
              showSelectedIcon: false,
              segments: [
                for (final e in options.entries) ButtonSegment<T>(value: e.key, label: Text(e.value)),
              ],
              selected: {value},
              onSelectionChanged: (s) => onChanged(s.first),
            ),
          ],
        ),
      );
}
