import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/day_plan.dart';
import '../../models/zone.dart';
import '../../providers/auth_provider.dart';
import '../../providers/device_provider.dart';
import '../../providers/irrigation_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/schedule_provider.dart';
import '../../providers/smart_irrigation_provider.dart';
import '../../providers/zone_provider.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass.dart';
import '../main_screen.dart';
import '../notifications/notifications_screen.dart';
import 'widgets/day_strip.dart';
import 'widgets/forecast_card.dart';
import 'widgets/moisture_card.dart';
import 'widgets/offline_banner.dart';
import 'widgets/simulator_banner.dart';
import 'widgets/weather_card.dart';
import 'widgets/zone_actions_sheet.dart';
import 'widgets/zone_card.dart';

/// Inicio: la franja del día, una tarjeta por zona y, debajo, la humedad y el
/// clima de la zona elegida.
class HomeTab extends StatefulWidget {
  const HomeTab({super.key});

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    // el tiempo transcurrido y la franja avanzan cada segundo
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final auth = context.watch<AuthProvider>();
    final device = context.watch<DeviceProvider>();
    final irr = context.watch<IrrigationProvider>();
    final sched = context.watch<ScheduleProvider>();
    final names = context.watch<ZoneProvider>();
    final smart = context.watch<SmartIrrigationProvider>();
    final notif = context.watch<NotificationProvider>();
    final now = DateTime.now();
    final selected = irr.selectedZone;

    final (statusText, statusColor) = device.simulando
        ? ('Simulador activo', c.warning)
        : irr.deviceOnline
            ? ('Programador conectado', c.success)
            : ('Sin conexión', c.textMuted);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            floating: true,
            snap: true,
            toolbarHeight: 76,
            titleSpacing: 20,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Mi riego', style: AppTheme.display(28, color: c.textPrimary)),
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(statusText,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontFamily: AppTheme.bodyFont, color: c.textSecondary, fontSize: 14)),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              // acciones agrupadas en una sola píldora
              Container(
                margin: const EdgeInsets.only(right: 16),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: GlassStyle.decoration(c, radius: 28),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Notificaciones',
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const NotificationsScreen()),
                      ),
                      icon: Badge(
                        isLabelVisible: notif.failureCount > 0,
                        backgroundColor: c.danger,
                        smallSize: 8,
                        child: Icon(Icons.notifications_none_rounded, color: c.textPrimary),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Mi cuenta',
                      onPressed: () => AppDrawerCallback.of(context)?.onOpen(),
                      icon: _Avatar(name: auth.userName),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                const SimulatorBanner(),
                const OfflineBanner(),
                DayStrip(
                  runs: DayPlan.today(sched.schedules, now),
                  now: now,
                  zoneName: names.nameOf,
                ),
                const SizedBox(height: 12),
                for (final zone in Zones.ids)
                  ZoneCard(
                    zone: zone,
                    name: names.nameOf(zone),
                    selected: selected == zone,
                    active: irr.zone(zone).isActive,
                    scheduledRun: irr.zone(zone).scheduledRun,
                    fault: irr.zone(zone).fault,
                    elapsed: irr.zone(zone).elapsedTime,
                    remaining: irr.zone(zone).remainingTime,
                    stopAt: irr.zone(zone).stopAt,
                    progress: irr.zone(zone).progress ??
                        DayPlan.progress(irr.zone(zone).startTime, irr.zone(zone).stopAt, now),
                    nextRun: DayPlan.next(sched.activeScheduleFor(zone), now),
                    smart: smart.settingsFor(zone).enabled,
                    onSelect: () => irr.selectZone(zone),
                    onToggle: () {
                      irr.selectZone(zone);
                      irr.toggleZone(zone);
                    },
                    onMore: () => showZoneActions(context,
                        irrigation: irr, zone: zone, name: names.nameOf(zone)),
                  ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Text('Suelo y clima de ${names.nameOf(selected)}',
                      style: AppTheme.display(19, color: c.textPrimary)),
                ),
                MoistureCard(zone: selected, zoneName: names.nameOf(selected)),
                const SizedBox(height: 12),
                const WeatherCard(),
                const ForecastCard(),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String? name;
  const _Avatar({required this.name});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final trimmed = name?.trim() ?? '';
    return CircleAvatar(
      radius: 15,
      backgroundColor: c.primary,
      child: Text(
        trimmed.isEmpty ? 'U' : trimmed.characters.first.toUpperCase(),
        style: TextStyle(color: c.onPrimary, fontSize: 14, fontWeight: FontWeight.w700),
      ),
    );
  }
}
