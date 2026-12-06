import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../l10n/tr.dart';
import '../../../models/forecast.dart';
import '../../../providers/forecast_provider.dart';
import '../../../providers/preferences_provider.dart';
import '../../../theme/app_theme.dart';

/// Tarjeta del Dashboard con el pronóstico de Open-Meteo.
class ForecastCard extends StatelessWidget {
  const ForecastCard({super.key});

  static IconData iconFor(int code) => switch (Forecast.conditionKey(code)) {
        'weather.clear' => Icons.wb_sunny_rounded,
        'weather.fog' => Icons.foggy,
        'weather.drizzle' => Icons.grain_rounded,
        'weather.rain' => Icons.umbrella_rounded,
        'weather.snow' => Icons.ac_unit_rounded,
        'weather.storm' => Icons.thunderstorm_rounded,
        _ => Icons.cloud_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final weather = context.watch<ForecastProvider>();
    final forecast = weather.forecast;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.colors.bgCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('weather.title'),
                  style: TextStyle(
                      color: context.colors.textPrimary, fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              if (weather.loading)
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              else if (weather.place != null) ...[
                IconButton(
                  tooltip: context.tr('weather.refresh'),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.refresh_rounded, color: context.colors.textSecondary, size: 20),
                  onPressed: () => weather.refresh(force: true),
                ),
                IconButton(
                  tooltip: context.tr('weather.remove'),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.location_off_rounded, color: context.colors.textSecondary, size: 20),
                  onPressed: weather.clear,
                ),
              ],
            ],
          ),
          if (weather.place == null) _Setup(weather: weather),
          if (weather.place != null) ...[
            Text(
              [weather.place!.name, weather.place!.region].where((s) => s.isNotEmpty).join(' · '),
              style: TextStyle(color: context.colors.textMuted, fontSize: 12),
            ),
          ],
          if (weather.errorKey != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(context.tr(weather.errorKey!),
                  style: TextStyle(color: context.colors.warning, fontSize: 12, height: 1.4)),
            ),
          if (weather.canOpenSettings)
            TextButton(onPressed: weather.openSettings, child: Text(context.tr('weather.openSettings'))),
          if (forecast != null) _Data(forecast: forecast, stale: weather.stale),
          const SizedBox(height: 10),
          Text(context.tr('weather.attribution'),
              style: TextStyle(color: context.colors.textMuted, fontSize: 10)),
        ],
      ),
    );
  }
}

/// Primera vez: explica para qué se usa la ubicación antes de pedir el permiso.
class _Setup extends StatelessWidget {
  final ForecastProvider weather;
  const _Setup({required this.weather});

  Future<void> _searchCity(BuildContext context) async {
    await showDialog<void>(context: context, builder: (_) => const _CityDialog());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        Text(context.tr('weather.consent'),
            style: TextStyle(color: context.colors.textSecondary, fontSize: 12, height: 1.4)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ElevatedButton.icon(
              onPressed: weather.loading
                  ? null
                  : () => weather.useMyLocation(context.trRead('weather.myLocation')),
              icon: const Icon(Icons.my_location_rounded, size: 18),
              label: Text(context.tr('weather.useLocation')),
            ),
            OutlinedButton.icon(
              onPressed: () => _searchCity(context),
              icon: const Icon(Icons.search_rounded, size: 18),
              label: Text(context.tr('weather.searchCity')),
            ),
          ],
        ),
      ],
    );
  }
}

class _CityDialog extends StatefulWidget {
  const _CityDialog();

  @override
  State<_CityDialog> createState() => _CityDialogState();
}

class _CityDialogState extends State<_CityDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _search() {
    final language = context.read<PreferencesProvider>().language.name;
    context.read<ForecastProvider>().search(_name.text, language: language);
  }

  @override
  Widget build(BuildContext context) {
    final weather = context.watch<ForecastProvider>();
    return AlertDialog(
      backgroundColor: context.colors.bgCard,
      title: Text(context.tr('weather.searchCity')),
      content: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _name,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  labelText: context.tr('weather.cityName'),
                  suffixIcon: IconButton(icon: const Icon(Icons.search_rounded), onPressed: _search),
                ),
              ),
              if (weather.loading)
                const Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()),
              if (weather.errorKey != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(context.tr(weather.errorKey!),
                      style: TextStyle(color: context.colors.warning, fontSize: 12)),
                ),
              for (final place in weather.results)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(place.name),
                  subtitle: Text(place.region, style: const TextStyle(fontSize: 12)),
                  onTap: () {
                    context.read<ForecastProvider>().choose(place);
                    Navigator.pop(context);
                  },
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('reports.cancel'))),
      ],
    );
  }
}

class _Data extends StatelessWidget {
  final Forecast forecast;
  final bool stale;
  const _Data({required this.forecast, required this.stale});

  @override
  Widget build(BuildContext context) {
    String two(int n) => n.toString().padLeft(2, '0');
    final at = forecast.fetchedAt;
    final labels = ['weather.today', 'weather.tomorrow', 'weather.dayAfter'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            Icon(ForecastCard.iconFor(forecast.weatherCode), color: context.colors.primary, size: 36),
            const SizedBox(width: 12),
            Text('${forecast.temperature.round()}°C',
                style: TextStyle(
                    color: context.colors.textPrimary, fontSize: 28, fontWeight: FontWeight.w800)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${context.tr(Forecast.conditionKey(forecast.weatherCode))}\n'
                '${context.tr('weather.humidity', {'n': '${forecast.humidity}'})}',
                style: TextStyle(color: context.colors.textSecondary, fontSize: 12, height: 1.4),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (var i = 0; i < forecast.days.length && i < labels.length; i++)
              Expanded(
                child: Column(
                  children: [
                    Text(context.tr(labels[i]),
                        style: TextStyle(color: context.colors.textMuted, fontSize: 11)),
                    const SizedBox(height: 4),
                    Icon(ForecastCard.iconFor(forecast.days[i].weatherCode),
                        color: context.colors.textSecondary, size: 20),
                    const SizedBox(height: 4),
                    Text('${forecast.days[i].maxTemp.round()}° / ${forecast.days[i].minTemp.round()}°',
                        style: TextStyle(color: context.colors.textPrimary, fontSize: 12)),
                    Text(context.tr('weather.rainChance', {'n': '${forecast.days[i].rainProbability}'}),
                        style: TextStyle(color: context.colors.accent, fontSize: 11)),
                  ],
                ),
              ),
          ],
        ),
        if (forecast.rainExpectedToday)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.colors.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.umbrella_rounded, color: context.colors.accent, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(context.tr('weather.rainAdvice'),
                      style: TextStyle(color: context.colors.textPrimary, fontSize: 12, height: 1.4)),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Text(
          '${context.tr(stale ? 'weather.staleAt' : 'weather.updatedAt')} '
          '${two(at.day)}/${two(at.month)} ${two(at.hour)}:${two(at.minute)}',
          style: TextStyle(color: stale ? context.colors.warning : context.colors.textMuted, fontSize: 11),
        ),
      ],
    );
  }
}
