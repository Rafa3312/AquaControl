import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import '../theme/glass.dart';
import '../theme/motion.dart';
import '../l10n/tr.dart';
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
    final c = context.colors;
    final destinations = [
      NavDestination(Icons.water_drop_outlined, Icons.water_drop_rounded, context.tr('nav.home')),
      NavDestination(Icons.grid_view_outlined, Icons.grid_view_rounded, context.tr('nav.zones')),
      NavDestination(Icons.schedule_outlined, Icons.schedule_rounded, context.tr('nav.programs')),
      NavDestination(Icons.bar_chart_outlined, Icons.bar_chart_rounded, context.tr('nav.reports')),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.overlay(c),
      child: AmbientBackground(
        child: Scaffold(
          key: _scaffoldKey,
          backgroundColor: Colors.transparent,
          extendBody: true,
          drawer: const ProfileDrawer(),
          // Las pantallas dejan ver el fondo de cristal: sin color propio
          body: Theme(
            data: Theme.of(context).copyWith(
              scaffoldBackgroundColor: Colors.transparent,
              appBarTheme: Theme.of(context).appBarTheme.copyWith(backgroundColor: c.bgPrimary.withAlpha(214)),
            ),
            child: _TabsWrapper(
              currentIndex: _currentIndex,
              tabs: _tabs,
              onAvatarTap: openDrawer,
            ),
          ),
          bottomNavigationBar: GlassNavBar(
            index: _currentIndex,
            items: destinations,
            onChanged: (i) => setState(() => _currentIndex = i),
          ),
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
      child: TabSwitcher(index: currentIndex, children: tabs),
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
