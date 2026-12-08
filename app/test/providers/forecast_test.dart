import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:irrigation_app/models/forecast.dart';
import 'package:irrigation_app/providers/forecast_provider.dart';
import 'package:irrigation_app/providers/preferences_provider.dart';
import 'package:irrigation_app/screens/home/widgets/forecast_card.dart';
import 'package:irrigation_app/services/location_service.dart';
import 'package:irrigation_app/services/weather_api.dart';
import 'package:irrigation_app/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pronóstico del clima: consumo de la API de terceros Open-Meteo, permiso de
/// ubicación, manejo de errores y caché.
Map<String, dynamic> sample({int todayRain = 10, num temperature = 20.7}) => {
      'current': {
        'temperature_2m': temperature,
        'relative_humidity_2m': 39,
        'precipitation': 0.0,
        'weather_code': 0,
      },
      'daily': {
        'time': ['2026-12-05', '2026-12-06', '2026-12-07'],
        'weather_code': [1, 61, 95],
        'temperature_2m_max': [22.2, 23.1, 21.9],
        'temperature_2m_min': [8.1, 8.2, 11.1],
        'precipitation_probability_max': [todayRain, 80, null],
        'precipitation_sum': [0.0, 4.5, 12.0],
      },
    };

class FakeLocation implements LocationService {
  LocationResult result = const LocationResult(LocationStatus.ok, latitude: 19.432608, longitude: -99.133209);
  int asked = 0;
  int settingsOpened = 0;

  @override
  Future<LocationResult> current() async {
    asked++;
    return result;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;
}

void main() {
  final requests = <Uri>[];
  var status = 200;
  Object body = sample();
  var offline = false;

  WeatherApi api() => WeatherApi(
        timeout: const Duration(milliseconds: 200),
        client: MockClient((request) async {
          requests.add(request.url);
          if (offline) throw http.ClientException('sin red');
          return http.Response.bytes(
            utf8.encode(body is String ? body as String : jsonEncode(body)),
            status,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    requests.clear();
    status = 200;
    body = sample();
    offline = false;
  });

  group('modelo', () {
    test('lee la respuesta de la API', () {
      final f = Forecast.fromJson(sample(), DateTime(2026, 12, 5, 13));
      expect(f.temperature, 20.7);
      expect(f.humidity, 39);
      expect(f.days.length, 3);
      expect(f.today!.maxTemp, 22.2);
      expect(f.days[1].rainProbability, 80);
      expect(f.days[2].rainProbability, 0, reason: 'probabilidad vacía = 0');
    });

    test('avisa de lluvia probable a partir de 60% (valor límite)', () {
      expect(Forecast.fromJson(sample(todayRain: 59), DateTime(2026)).rainExpectedToday, isFalse);
      expect(Forecast.fromJson(sample(todayRain: 60), DateTime(2026)).rainExpectedToday, isTrue);
    });

    test('rechaza respuestas incompletas o con tipos inesperados', () {
      for (final bad in <Map<String, dynamic>>[
        {},
        {'current': {}, 'daily': {}},
        {...sample(), 'current': {'temperature_2m': 'frío'}},
        {
          ...sample(),
          'daily': {...sample()['daily'] as Map, 'temperature_2m_max': [1.0]},
        },
        {
          ...sample(),
          'daily': {...sample()['daily'] as Map, 'time': ['no es fecha', 'x', 'y']},
        },
      ]) {
        expect(() => Forecast.fromJson(bad, DateTime(2026)), throwsFormatException, reason: '$bad');
      }
    });

    test('describe los códigos de clima WMO', () {
      expect(Forecast.conditionKey(0), 'weather.clear');
      expect(Forecast.conditionKey(3), 'weather.cloudy');
      expect(Forecast.conditionKey(48), 'weather.fog');
      expect(Forecast.conditionKey(53), 'weather.drizzle');
      expect(Forecast.conditionKey(65), 'weather.rain');
      expect(Forecast.conditionKey(81), 'weather.rain');
      expect(Forecast.conditionKey(75), 'weather.snow');
      expect(Forecast.conditionKey(86), 'weather.snow');
      expect(Forecast.conditionKey(99), 'weather.storm');
      expect(Forecast.conditionKey(40), 'weather.cloudy');
      for (final code in [0, 3, 45, 51, 61, 71, 95]) {
        expect(ForecastCard.iconFor(code), isA<IconData>());
      }
    });

    test('un lugar guardado inválido se descarta', () {
      expect(GeoPlace.tryParse(null), isNull);
      expect(GeoPlace.tryParse({'latitude': 'x', 'longitude': 0}), isNull);
      expect(GeoPlace.tryParse({'latitude': 91, 'longitude': 0}), isNull);
      expect(GeoPlace.tryParse({'latitude': 0, 'longitude': 181}), isNull);
      expect(GeoPlace.tryParse({'latitude': 19.4, 'longitude': -99.1})!.name, '');
    });
  });

  group('cliente de la API', () {
    test('manda por HTTPS solo coordenadas redondeadas a ~1 km', () async {
      await api().forecast(19.432608, -99.133209);

      final url = requests.single;
      expect(url.scheme, 'https');
      expect(url.host, 'api.open-meteo.com');
      expect(url.queryParameters['latitude'], '19.43');
      expect(url.queryParameters['longitude'], '-99.13');
      expect(url.queryParameters.keys.toSet(),
          {'latitude', 'longitude', 'current', 'daily', 'timezone', 'forecast_days'});
    });

    test('busca ciudades y arma la región', () async {
      body = {
        'results': [
          {'name': 'Querétaro', 'admin1': 'Querétaro', 'country': 'México', 'latitude': 20.59, 'longitude': -100.39},
          {'name': 'Rota', 'latitude': 'x', 'longitude': 0},
        ],
      };

      final places = await api().search('  Queretaro ', language: 'es');

      expect(places.single.name, 'Querétaro');
      expect(places.single.region, 'Querétaro, México');
      expect(requests.single.host, 'geocoding-api.open-meteo.com');
      expect(requests.single.queryParameters['name'], 'Queretaro');
    });

    test('sin coincidencias devuelve una lista vacía', () async {
      body = <String, dynamic>{'generationtime_ms': 1};
      expect(await api().search('zzzz'), isEmpty);
    });

    Future<WeatherError> errorOf(Future<Object?> call) async {
      try {
        await call;
      } on WeatherException catch (e) {
        return e.error;
      }
      throw StateError('no lanzó');
    }

    test('distingue sin Internet, error del servidor y datos ilegibles', () async {
      offline = true;
      expect(await errorOf(api().forecast(1, 1)), WeatherError.network);
      offline = false;
      status = 500;
      expect(await errorOf(api().forecast(1, 1)), WeatherError.server);
      status = 200;
      body = 'no es json';
      expect(await errorOf(api().forecast(1, 1)), WeatherError.format);
      body = '[1,2]';
      expect(await errorOf(api().forecast(1, 1)), WeatherError.format);
      body = {'results': 'x'};
      expect(await errorOf(api().search('abc')), WeatherError.format);
    });

    test('si el servidor tarda demasiado cuenta como sin conexión', () async {
      final slow = WeatherApi(
        timeout: const Duration(milliseconds: 20),
        client: MockClient((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          return http.Response('{}', 200);
        }),
      );
      expect(await errorOf(slow.forecast(1, 1)), WeatherError.network);
    });
  });

  group('provider', () {
    late FakeLocation location;
    var now = DateTime(2026, 12, 5, 13);

    ForecastProvider build() => ForecastProvider(api: api(), location: location, clock: () => now);

    setUp(() {
      location = FakeLocation();
      now = DateTime(2026, 12, 5, 13);
    });

    test('al abrir sin lugar guardado no pide permiso ni consulta nada', () async {
      final weather = build();
      await weather.load();
      expect(location.asked, 0);
      expect(requests, isEmpty);
      expect(weather.place, isNull);
    });

    test('usar mi ubicación guarda el lugar redondeado y trae el pronóstico', () async {
      final weather = build();

      await weather.useMyLocation('Mi ubicación');

      expect(weather.place!.latitude, 19.43);
      expect(weather.forecast!.temperature, 20.7);
      expect(weather.errorKey, isNull);
      expect(weather.loading, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('weather_place'), isNot(contains('19.432608')));
    });

    test('cada motivo por el que no hay ubicación tiene su mensaje', () async {
      final expected = {
        LocationStatus.serviceOff: 'weather.error.serviceOff',
        LocationStatus.denied: 'weather.error.denied',
        LocationStatus.deniedForever: 'weather.error.deniedForever',
        LocationStatus.error: 'weather.error.location',
      };
      for (final entry in expected.entries) {
        location.result = LocationResult(entry.key);
        final weather = build();
        await weather.useMyLocation('x');
        expect(weather.errorKey, entry.value);
        expect(weather.canOpenSettings, entry.key == LocationStatus.deniedForever);
        expect(weather.place, isNull);
      }
      expect(requests, isEmpty, reason: 'sin ubicación no se llama a la API');
      await build().openSettings();
      expect(location.settingsOpened, 1);
    });

    test('al reabrir muestra la caché y no vuelve a consultar si tiene menos de 30 min', () async {
      await build().useMyLocation('Mi ubicación');
      requests.clear();

      now = now.add(const Duration(minutes: 30));
      final reopened = build();
      await reopened.load();

      expect(reopened.forecast!.temperature, 20.7);
      expect(reopened.stale, isFalse);
      expect(requests, isEmpty);
    });

    test('pasados 30 minutos se renueva', () async {
      await build().useMyLocation('Mi ubicación');
      requests.clear();
      body = sample(temperature: 25);

      now = now.add(const Duration(minutes: 31));
      final reopened = build();
      await reopened.load();

      expect(requests.length, 1);
      expect(reopened.forecast!.temperature, 25);
    });

    test('sin Internet conserva el último pronóstico y avisa que es viejo', () async {
      await build().useMyLocation('Mi ubicación');
      offline = true;
      now = now.add(const Duration(hours: 2));

      final reopened = build();
      await reopened.load();

      expect(reopened.forecast!.temperature, 20.7);
      expect(reopened.stale, isTrue);
      expect(reopened.errorKey, 'weather.error.network');
    });

    test('errores del servidor y de formato', () async {
      final weather = build();
      status = 503;
      await weather.useMyLocation('x');
      expect(weather.errorKey, 'weather.error.server');
      status = 200;
      body = <String, dynamic>{'current': 1};
      await weather.refresh(force: true);
      expect(weather.errorKey, 'weather.error.format');
    });

    test('buscar ciudad valida el nombre y avisa si no hay resultados', () async {
      final weather = build();

      await weather.search('ab');
      expect(weather.errorKey, 'weather.error.shortName');
      expect(requests, isEmpty);

      body = <String, dynamic>{};
      await weather.search('abcd');
      expect(weather.errorKey, 'weather.error.noResults');

      offline = true;
      await weather.search('abcd');
      expect(weather.errorKey, 'weather.error.network');
    });

    test('elegir otra ciudad no deja ver el clima de la anterior si falla', () async {
      final weather = build();
      await weather.useMyLocation('Mi ubicación');
      offline = true;

      await weather.choose(const GeoPlace(name: 'Otra', latitude: 25.0, longitude: -100.0));

      expect(weather.forecast, isNull);
      expect(weather.place!.name, 'Otra');
    });

    test('quitar la ubicación borra todo del teléfono', () async {
      final weather = build();
      await weather.useMyLocation('Mi ubicación');

      await weather.clear();

      expect(weather.place, isNull);
      expect(weather.forecast, isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('weather_place'), isNull);
      expect(prefs.getString('weather_cache'), isNull);
      await weather.refresh(); // sin lugar no hace nada
      expect(weather.loading, isFalse);
    });

    test('datos guardados dañados se ignoran', () async {
      SharedPreferences.setMockInitialValues(
          {'weather_place': 'no json', 'weather_cache': '{"at":"2026-12-05T10:00:00","data":{}}'});
      final weather = build();
      await weather.load();
      expect(weather.place, isNull);
      expect(weather.forecast, isNull);
    });
  });

  group('tarjeta del Dashboard', () {
    late FakeLocation location;
    late ForecastProvider weather;

    Future<void> open(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<PreferencesProvider>(create: (_) => PreferencesProvider()),
          ChangeNotifierProvider<ForecastProvider>.value(value: weather),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: SingleChildScrollView(child: ForecastCard())),
        ),
      ));
    }

    Future<void> frame(WidgetTester tester) async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    setUp(() {
      location = FakeLocation();
      weather = ForecastProvider(api: api(), location: location, clock: () => DateTime(2026, 12, 5, 13, 5));
    });

    testWidgets('explica el uso de la ubicación antes de pedirla', (tester) async {
      await open(tester);

      expect(find.textContaining('ubicación aproximada'), findsOneWidget);
      expect(find.text('Usar mi ubicación'), findsOneWidget);
      expect(find.text('Buscar ciudad'), findsOneWidget);
      expect(location.asked, 0);
    });

    testWidgets('con la ubicación muestra temperatura, 3 días, aviso de lluvia y la fuente', (tester) async {
      body = sample(todayRain: 90);
      await open(tester);

      await tester.tap(find.text('Usar mi ubicación'));
      await frame(tester);

      expect(find.text('21°C'), findsOneWidget);
      expect(find.text('Hoy'), findsOneWidget);
      expect(find.text('Mañana'), findsOneWidget);
      expect(find.text('Lluvia 90%'), findsOneWidget);
      expect(find.textContaining('Es probable que hoy llueva'), findsOneWidget);
      expect(find.textContaining('Open-Meteo.com'), findsOneWidget);
      expect(find.textContaining('05/12 13:05'), findsOneWidget);

      await tester.tap(find.byTooltip('Quitar ubicación'));
      await frame(tester);
      expect(find.text('Usar mi ubicación'), findsOneWidget);
    });

    testWidgets('permiso bloqueado: muestra el motivo y el botón de ajustes', (tester) async {
      location.result = const LocationResult(LocationStatus.deniedForever);
      await open(tester);

      await tester.tap(find.text('Usar mi ubicación'));
      await frame(tester);
      expect(find.textContaining('bloqueado'), findsOneWidget);

      await tester.tap(find.text('Abrir ajustes'));
      await frame(tester);
      expect(location.settingsOpened, 1);
    });

    testWidgets('sin permisos se puede elegir la ciudad por nombre', (tester) async {
      await open(tester);
      await tester.tap(find.text('Buscar ciudad'));
      await tester.pumpAndSettle();

      body = {
        'results': [
          {'name': 'Querétaro', 'admin1': 'Querétaro', 'country': 'México', 'latitude': 20.59, 'longitude': -100.39},
        ],
      };
      await tester.enterText(find.byType(TextField), 'Queretaro');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await frame(tester);
      expect(find.text('Querétaro, México'), findsOneWidget);

      body = sample();
      await tester.tap(find.text('Querétaro, México'));
      await frame(tester);

      expect(find.text('21°C'), findsOneWidget);
      expect(location.asked, 0);
    });
  });
}
