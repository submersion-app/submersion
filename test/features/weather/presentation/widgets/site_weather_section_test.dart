import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/weather/data/repositories/site_forecast_repository.dart';
import 'package:submersion/features/weather/domain/entities/forecast_series.dart';
import 'package:submersion/features/weather/domain/entities/site_forecast.dart';
import 'package:submersion/features/weather/presentation/providers/site_forecast_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/forecast_day_strip.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/forecast_text.dart';
import 'package:submersion/features/weather/presentation/widgets/site_weather/site_weather_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/recording_url_launcher.dart';

/// Silfra in Iceland, where the clocks show UTC all year.
const _place = GeoPoint(64.255, -21.117);

/// A Monday, 09:00 at the site.
final _now = DateTime.utc(2026, 12, 21, 9);

/// Metres per second that read as whole km/h.
double _kmh(num speed) => speed / 3.6;

/// Six days in which day n blows 10 + n km/h, with 0.5 + n/10 m waves.
ForecastReading<WeatherHour> _weather({
  DateTime? start,
  DateTime? fetchedAt,
  double Function(DateTime time)? wind,
  double Function(DateTime time)? temp,
}) => ForecastReading(
  fetchedAt: fetchedAt ?? _now,
  series: ForecastSeries(
    hours: [
      for (var i = 0; i < 6 * 24; i++)
        () {
          final time = (start ?? DateTime.utc(2026, 12, 21)).add(
            Duration(hours: i),
          );
          return WeatherHour(
            time: time,
            airTemp: temp?.call(time) ?? 26,
            windSpeed: wind?.call(time) ?? _kmh(10 + time.day - 21),
            windGust: _kmh(23),
            windDirection: 45,
            weatherCode: 0,
            rainChance: 40,
          );
        }(),
    ],
  ),
);

ForecastReading<SeaHour> _sea({DateTime? fetchedAt, double? waterTemp = 28}) =>
    ForecastReading(
      fetchedAt: fetchedAt ?? _now,
      series: ForecastSeries(
        hours: [
          for (var i = 0; i < 6 * 24; i++)
            () {
              final time = DateTime.utc(2026, 12, 21).add(Duration(hours: i));
              return SeaHour(
                time: time,
                waveHeight: 0.5 + (time.day - 21) / 10,
                wavePeriod: 6,
                waterTemp: waterTemp,
              );
            }(),
        ],
      ),
    );

SiteForecastSnapshot _full() =>
    SiteForecastSnapshot(weather: _weather(), sea: _sea());

void main() {
  late List<SiteForecastPlace> asked;

  setUp(() => asked = []);

  Future<void> pump(
    WidgetTester tester, {
    SiteForecastSnapshot? snapshot,
    Stream<SiteForecastSnapshot> Function()? stream,
    GeoPoint location = _place,
    WaterType? waterType,
    bool enclosed = false,
    AppSettings settings = const AppSettings(),
    Size size = const Size(400, 900),
    double textScale = 1,
    Locale locale = const Locale('en'),
    DateTime? now,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(settings),
    );
    await withClock(Clock.fixed(now ?? _now), () async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            siteForecastProvider.overrideWith((ref, place) {
              asked.add(place);
              return stream?.call() ?? Stream.value(snapshot!);
            }),
          ],
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: SiteWeatherSection(
                  location: location,
                  waterType: waterType,
                  enclosed: enclosed,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    });
  }

  /// Runs [act] and the frames after it on the fixed clock.
  Future<void> act(WidgetTester tester, Future<void> Function() act) =>
      withClock(Clock.fixed(_now), () async {
        await act();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      });

  Finder tile(int day) => find.byKey(ValueKey('siteWeatherDay-2026-12-$day'));
  Finder inTile(int day, String text) =>
      find.descendant(of: tile(day), matching: find.text(text));

  testWidgets("shows now, five days and the first day's parts", (tester) async {
    await pump(tester, snapshot: _full());

    expect(find.text('Weather'), findsOneWidget);
    expect(find.text('26°C'), findsOneWidget);
    expect(find.text('Clear sky'), findsOneWidget);
    expect(find.text('Sea 28°C'), findsOneWidget);
    expect(inTile(21, 'Today'), findsOneWidget);
    expect(inTile(22, 'Tue'), findsOneWidget);
    expect(inTile(25, 'Fri'), findsOneWidget);
    expect(tile(26), findsNothing);
    expect(inTile(25, '14 km/h'), findsOneWidget);
    expect(inTile(25, '0.9m'), findsOneWidget);
    expect(find.text('Morning'), findsOneWidget);
    expect(find.text('Midday'), findsOneWidget);
    expect(find.text('Afternoon'), findsOneWidget);
    expect(find.text('Rain 40%'), findsNWidgets(3));
    // Now, and each part of today.
    expect(find.text('Wind 10 km/h NE'), findsNWidgets(4));
    expect(find.text('Gusts 23 km/h'), findsNWidgets(4));
    expect(find.text('Waves 0.5m, 6 s'), findsNWidgets(4));
    expect(find.text('Waves are an offshore estimate.'), findsOneWidget);
    expect(find.text('Weather data by Open-Meteo.com'), findsOneWidget);
  });

  // Bendickson Reef, 30 km off Florida's west coast. The hours are given in
  // UTC, and each blows as many km/h as its own hour in UTC.
  for (final (name, now, day, winds) in [
    // On daylight saving time, as ashore: 06:00 is 10:00 UTC.
    ('in summer', DateTime.utc(2027, 7, 5, 13), '2027-07-06', [14, 18, 22]),
    // Seen on the Friday before the clocks go forward on Sunday.
    ('before', DateTime.utc(2027, 3, 12, 14), '2027-03-13', [15, 19, 23]),
    ('after', DateTime.utc(2027, 3, 12, 14), '2027-03-14', [14, 18, 22]),
  ]) {
    testWidgets("a day's parts go by the clocks at the site, $name", (
      tester,
    ) async {
      await pump(
        tester,
        location: const GeoPoint(28.529, -82.978),
        now: now,
        snapshot: SiteForecastSnapshot(
          weather: _weather(
            start: DateTime.utc(now.year, now.month, now.day - 1),
            fetchedAt: now,
            wind: (time) => _kmh(time.hour),
          ),
        ),
      );

      await withClock(Clock.fixed(now), () async {
        await tester.tap(find.byKey(ValueKey('siteWeatherDay-$day')));
        await tester.pump();
      });

      final shown = [
        for (final text in tester.widgetList<Text>(find.textContaining('Wind')))
          text.data,
      ];
      // The first is the wind now.
      expect(shown.skip(1), [for (final wind in winds) 'Wind $wind km/h NE']);
    });
  }

  testWidgets('tapping a day shows its parts', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, snapshot: _full());

    expect(tester.getSemantics(tile(21)), isSemantics(isSelected: true));
    expect(tester.getSemantics(tile(23)), isSemantics(isSelected: false));

    await act(tester, () => tester.tap(tile(23)));

    expect(find.text('Wind 12 km/h NE'), findsNWidgets(3));
    expect(tester.getSemantics(tile(21)), isSemantics(isSelected: false));
    expect(
      tester.getSemantics(tile(23)),
      isSemantics(isSelected: true, isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('a day reads in full to a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, snapshot: _full());

    final label = tester.getSemantics(tile(22)).label;
    for (final part in [
      'Tuesday',
      'Clear sky',
      'High 26°C',
      'Low 26°C',
      'Wind 11 km/h',
      'Waves 0.6m',
    ]) {
      expect(label, contains(part));
    }
    handle.dispose();
  });

  for (final (high, low, spoken) in [
    (27.0, null, 'Tuesday, High 27°C'),
    (null, 24.0, 'Tuesday, Low 24°C'),
  ]) {
    testWidgets('a lone temperature is read as "$spoken"', (tester) async {
      final handle = tester.ensureSemantics();
      final day = ForecastDay(
        date: DateTime.utc(2026, 12, 22),
        parts: const [],
        high: high,
        low: low,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ForecastDayStrip(
              forecast: SiteForecast(siteNow: _now, days: [day]),
              selected: day,
              hasWaves: false,
              text: ForecastText(
                AppLocalizationsEn(),
                const UnitFormatter(AppSettings()),
              ),
              onSelected: (_) {},
            ),
          ),
        ),
      );

      expect(tester.getSemantics(tile(22)).label, spoken);
      handle.dispose();
    });
  }

  testWidgets('the credit is tall enough to hit', (tester) async {
    await pump(tester, snapshot: _full());

    final link = find.ancestor(
      of: find.text('Weather data by Open-Meteo.com'),
      matching: find.byType(InkWell),
    );
    expect(
      tester.getSize(link).height,
      greaterThanOrEqualTo(kMinInteractiveDimension),
    );
  });

  testWidgets('the credit opens the source', (tester) async {
    final launcher = useRecordingUrlLauncher();
    await pump(tester, snapshot: _full());

    await tester.ensureVisible(find.text('Weather data by Open-Meteo.com'));
    await act(
      tester,
      () => tester.tap(find.text('Weather data by Open-Meteo.com')),
    );

    expect(launcher.launched, ['https://open-meteo.com/']);
  });

  testWidgets('follows the units of the diver', (tester) async {
    await pump(
      tester,
      snapshot: _full(),
      settings: const AppSettings(
        depthUnit: DepthUnit.feet,
        temperatureUnit: TemperatureUnit.fahrenheit,
      ),
    );

    expect(find.text('79°F'), findsOneWidget);
    expect(inTile(25, '8 kts'), findsOneWidget);
    expect(inTile(25, '3.0ft'), findsOneWidget);
    expect(find.text('Sea 82°F'), findsOneWidget);
  });

  testWidgets('just below zero reads as zero, without a minus', (tester) async {
    await pump(
      tester,
      snapshot: SiteForecastSnapshot(
        weather: _weather(temp: (_) => -0.3),
        sea: _sea(waterTemp: -0.4),
      ),
    );

    expect(find.text('0°C'), findsOneWidget);
    expect(find.text('Sea 0°C'), findsOneWidget);
    expect(inTile(22, '0° / 0°'), findsOneWidget);
    expect(find.textContaining('-0'), findsNothing);
  });

  testWidgets('no sea data leaves out waves, sea and the offshore note', (
    tester,
  ) async {
    await pump(
      tester,
      snapshot: SiteForecastSnapshot(
        weather: _weather(),
        sea: ForecastReading(
          // Older than the weather, and not on show, so not what the card
          // is dated by.
          fetchedAt: _now.subtract(const Duration(minutes: 40)),
          series: const ForecastSeries(hours: []),
        ),
      ),
    );

    expect(find.textContaining('Waves'), findsNothing);
    expect(find.textContaining('Sea '), findsNothing);
    expect(find.text('--'), findsNothing);
    final updated = tester.widget<Text>(find.textContaining('Updated')).data!;
    expect(updated, contains(_localTime(_now)));
  });

  testWidgets('the sea failing alone says so', (tester) async {
    await pump(
      tester,
      snapshot: SiteForecastSnapshot(weather: _weather(), seaFailed: true),
    );

    expect(find.text('Waves unavailable'), findsOneWidget);
    expect(find.text('Could not update'), findsNothing);
    expect(inTile(21, 'Today'), findsOneWidget);
  });

  testWidgets('a stale forecast that failed to update says when it is from', (
    tester,
  ) async {
    final fetched = _now.subtract(const Duration(days: 2));
    await pump(
      tester,
      snapshot: SiteForecastSnapshot(
        weather: _weather(fetchedAt: fetched),
        sea: _sea(fetchedAt: fetched),
        weatherFailed: true,
        seaFailed: true,
      ),
    );

    expect(find.text('Updated Sat ${_localTime(fetched)}'), findsOneWidget);
    expect(find.text('Could not update'), findsOneWidget);
    expect(find.text('Waves unavailable'), findsNothing);
  });

  testWidgets('a forecast with three days left shows three', (tester) async {
    // Late on Wednesday at the site: Thursday comes first, by its own name.
    await pump(tester, snapshot: _full(), now: DateTime.utc(2026, 12, 23, 20));

    expect(tile(23), findsNothing);
    expect(inTile(24, 'Thu'), findsOneWidget);
    expect(tile(26), findsOneWidget);
    expect(find.text('Today'), findsNothing);
  });

  testWidgets('nothing yet shows progress', (tester) async {
    await pump(tester, snapshot: const SiteForecastSnapshot(refreshing: true));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Forecast unavailable'), findsNothing);
  });

  testWidgets('no forecast offers a retry, which asks again', (tester) async {
    await pump(
      tester,
      snapshot: const SiteForecastSnapshot(weatherFailed: true),
    );
    expect(find.text('Forecast unavailable'), findsOneWidget);
    expect(asked, hasLength(1));

    await act(tester, () => tester.tap(find.text('Retry')));

    expect(asked, hasLength(2));
  });

  testWidgets('a saved forecast with no days left counts as none', (
    tester,
  ) async {
    await pump(
      tester,
      snapshot: SiteForecastSnapshot(weather: _weather(), weatherFailed: true),
      now: DateTime.utc(2026, 12, 27, 9),
    );

    expect(find.text('Forecast unavailable'), findsOneWidget);
  });

  testWidgets('a cache that cannot open shows as unavailable', (tester) async {
    await pump(tester, stream: () => Stream.error(StateError('no database')));

    expect(find.text('Forecast unavailable'), findsOneWidget);
  });

  testWidgets('fresh water shows the waves of a great lake', (tester) async {
    await pump(
      tester,
      waterType: WaterType.fresh,
      snapshot: SiteForecastSnapshot(
        weather: _weather(),
        sea: _sea(waterTemp: null),
      ),
    );

    expect(inTile(21, '0.5m'), findsOneWidget);
    expect(find.text('Waves are an offshore estimate.'), findsOneWidget);
    expect(find.textContaining('Sea '), findsNothing);
  });

  testWidgets('a quarry beside a great lake shows none of its waves', (
    tester,
  ) async {
    await pump(
      tester,
      waterType: WaterType.fresh,
      enclosed: true,
      snapshot: SiteForecastSnapshot(
        weather: _weather(),
        sea: _sea(waterTemp: null),
      ),
    );

    expect(find.textContaining('Waves'), findsNothing);
    expect(inTile(21, '0.5m'), findsNothing);
  });

  testWidgets('fresh water by the coast shows none of the sea', (tester) async {
    await pump(tester, snapshot: _full(), waterType: WaterType.fresh);

    expect(find.textContaining('Waves'), findsNothing);
    expect(find.textContaining('Sea '), findsNothing);
  });

  testWidgets('a quarry known to have no waves does not miss them', (
    tester,
  ) async {
    await pump(
      tester,
      waterType: WaterType.fresh,
      snapshot: SiteForecastSnapshot(
        weather: _weather(),
        sea: ForecastReading(
          fetchedAt: _now.subtract(const Duration(days: 1)),
          series: const ForecastSeries(hours: []),
        ),
        seaFailed: true,
      ),
    );

    expect(find.text('Waves unavailable'), findsNothing);
  });

  for (final (waterType, shown) in [
    (WaterType.salt, findsOneWidget),
    (WaterType.brackish, findsOneWidget),
    (WaterType.fresh, findsNothing),
    (null, findsNothing),
  ]) {
    testWidgets('sea temperature without waves, water type $waterType', (
      tester,
    ) async {
      await pump(
        tester,
        waterType: waterType,
        snapshot: SiteForecastSnapshot(
          weather: _weather(),
          sea: ForecastReading(
            fetchedAt: _now,
            series: ForecastSeries(hours: [SeaHour(time: _now, waterTemp: 27)]),
          ),
        ),
      );

      expect(find.text('Sea 27°C'), shown);
      expect(find.textContaining('Waves'), findsNothing);
    });
  }

  testWidgets('asks for the place with what is known of its water', (
    tester,
  ) async {
    await pump(
      tester,
      waterType: WaterType.brackish,
      enclosed: true,
      snapshot: _full(),
    );

    expect(asked, [
      (location: _place, waterType: WaterType.brackish, enclosed: true),
    ]);
  });

  testWidgets('another location opens on its first day', (tester) async {
    await pump(tester, snapshot: _full());
    await act(tester, () => tester.tap(tile(23)));
    expect(find.text('Wind 12 km/h NE'), findsNWidgets(3));

    await pump(tester, snapshot: _full(), location: const GeoPoint(27.8, 34.3));

    expect(find.text('Wind 12 km/h NE'), findsNothing);
  });

  testWidgets('an open card moves on once its day is over', (tester) async {
    final snapshots = StreamController<SiteForecastSnapshot>();
    addTearDown(snapshots.close);
    await pump(tester, stream: () => snapshots.stream);
    await withClock(Clock.fixed(_now), () async {
      snapshots.add(_full());
      await tester.pump();
      await tester.pump();
    });
    expect(inTile(21, 'Today'), findsOneWidget);

    await withClock(Clock.fixed(DateTime.utc(2026, 12, 21, 19, 5)), () async {
      snapshots.add(_full().copyWith(refreshing: true));
      await tester.pump();
      await tester.pump();
    });

    expect(tile(21), findsNothing);
    expect(find.text('Wind 11 km/h NE'), findsNWidgets(3));
  });

  testWidgets('a mouse can drag to the last day when the strip is too wide', (
    tester,
  ) async {
    await pump(tester, snapshot: _full(), textScale: 2);
    expect(tester.getRect(tile(25)).left, greaterThan(400));

    await act(
      tester,
      () => tester.drag(
        tile(22),
        const Offset(-600, 0),
        kind: PointerDeviceKind.mouse,
      ),
    );

    expect(tester.getRect(tile(25)).right, lessThanOrEqualTo(400));
  });

  for (final width in [320.0, 400.0, 1200.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('extremes fit at $width wide, text at $scale', (
        tester,
      ) async {
        await pump(
          tester,
          size: Size(width, 900),
          textScale: scale,
          locale: const Locale('de'),
          snapshot: SiteForecastSnapshot(
            weather: _weather(
              wind: (_) => 35,
              temp: (_) => -20,
              fetchedAt: _now.subtract(const Duration(days: 1)),
            ),
            sea: _sea(),
            weatherFailed: true,
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.text('126 km/h'), findsNWidgets(5));
      });
    }
  }
}

/// [instant] as the card writes a time: the device's clock, 12-hour format.
String _localTime(DateTime instant) =>
    const AppSettings().timeFormat == TimeFormat.twelveHour
    ? _format('h:mm a', instant)
    : _format('HH:mm', instant);

String _format(String pattern, DateTime instant) =>
    DateFormat(pattern).format(instant.toLocal());
