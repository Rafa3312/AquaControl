import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../theme/app_theme.dart';
import '../l10n/tr.dart';
import '../providers/auth_provider.dart';
import 'home/home_tab.dart';
import 'programs/programs_tab.dart';
import 'zones/zones_tab.dart';
import 'reports/reports_tab.dart';
import 'profile/profile_drawer.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  static const _tabs = [HomeTab(), ZonesTab(), ProgramsTab(), ReportsTab()];

  void openDrawer() => _scaffoldKey.currentState?.openDrawer();

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.overlay(context.colors),
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: context.colors.bgPrimary,
        drawer: const ProfileDrawer(),
        // Pasar el callback para abrir drawer a las tabs que lo necesiten
        body: _TabsWrapper(
          currentIndex: _currentIndex,
          tabs: _tabs,
          onAvatarTap: openDrawer,
        ),
        bottomNavigationBar: _BottomNav(
          currentIndex: _currentIndex,
          onTap: (i) => setState(() => _currentIndex = i),
        ),
      ),
    );
  }
}

// Wrapper que inyecta el callback de avatar vía InheritedWidget ligero
class _TabsWrapper extends StatelessWidget {
  final int currentIndex;
  final List<Widget> tabs;
  final VoidCallback onAvatarTap;

  const _TabsWrapper({
    required this.currentIndex,
    required this.tabs,
    required this.onAvatarTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppDrawerCallback(
      onOpen: onAvatarTap,
      child: IndexedStack(index: currentIndex, children: tabs),
    );
  }
}

/// InheritedWidget para que las tabs puedan abrir el drawer
/// sin conocer el Scaffold directamente.
class AppDrawerCallback extends InheritedWidget {
  final VoidCallback onOpen;
  const AppDrawerCallback({super.key, required this.onOpen, required super.child});

  static AppDrawerCallback? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppDrawerCallback>();

  @override
  bool updateShouldNotify(AppDrawerCallback old) => onOpen != old.onOpen;
}

// ══════════════════════════════════════════════════════════════════════════════
// Bottom Navigation Bar estilo Spotify
// ══════════════════════════════════════════════════════════════════════════════

class _BottomNav extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const _BottomNav({required this.currentIndex, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final items = [
      (Icons.water_drop_outlined, Icons.water_drop_rounded, context.tr('nav.home')),
      (Icons.grid_view_outlined, Icons.grid_view_rounded, context.tr('nav.zones')),
      (Icons.schedule_outlined, Icons.schedule_rounded, context.tr('nav.programs')),
      (Icons.bar_chart_outlined, Icons.bar_chart_rounded, context.tr('nav.reports')),
    ];

    // barra flotante en forma de píldora
    return ColoredBox(
      color: c.bgPrimary,
      child: SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: c.navBg,
            borderRadius: BorderRadius.circular(34),
            border: Border.all(color: c.divider),
          ),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: _NavItem(
                    icon: items[i].$1,
                    activeIcon: items[i].$2,
                    label: items[i].$3,
                    selected: currentIndex == i,
                    onTap: () => onTap(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? c.bgCardLight : Colors.transparent,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 52,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(selected ? activeIcon : icon, color: selected ? c.primary : c.textSecondary, size: 22),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? c.textPrimary : c.textSecondary,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
