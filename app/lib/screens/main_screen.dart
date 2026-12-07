import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/device_provider.dart';
import '../providers/history_provider.dart';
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
  static const _reportsIndex = 3;

  late final DeviceProvider _device;
  bool _wasConnected = false;

  void openDrawer() => _scaffoldKey.currentState?.openDrawer();

  @override
  void initState() {
    super.initState();
    _device = context.read<DeviceProvider>();
    _device.addListener(_onDeviceChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncHistory());
  }

  @override
  void dispose() {
    _device.removeListener(_onDeviceChanged);
    super.dispose();
  }

  /// Al conectarse con el programador se leen sus riegos para Reportes.
  void _onDeviceChanged() {
    final connected = _device.isConnected;
    if (connected && !_wasConnected) _syncHistory();
    _wasConnected = connected;
  }

  void _syncHistory() {
    if (!mounted) return;
    context.read<HistoryProvider>().syncFromDevice(_device.getHistory);
  }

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
            onChanged: (i) {
              setState(() => _currentIndex = i);
              if (i == _reportsIndex) _syncHistory(); // riegos nuevos al abrir Reportes
            },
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
