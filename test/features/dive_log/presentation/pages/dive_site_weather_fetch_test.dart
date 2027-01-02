import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_site_weather.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';

import '../../../../helpers/derived_refresh_recorder.dart';
import '../../../../helpers/test_database.dart';

/// The fetch a saved sitting starts for a dive moved to a located site
/// (#5427), against the archive and the database.
void main() {
  const here = GeoPoint(12.5, -68.25);
  late AppDatabase db;
  late DiveRepository repository;
  late int status;
  late bool emptyHours;

  String payload() {
    final times = [
      for (var h = 0; h < 24; h++)
        '2024-06-15T${h.toString().padLeft(2, '0')}:00',
    ];
    List<Object?> each(Object v) => [
      for (var _ in times) emptyHours ? null : v,
    ];
    return jsonEncode({
      'hourly': {
        'time': times,
        'temperature_2m': each(27.0),
        'relative_humidity_2m': each(70.0),
        'precipitation': each(0.0),
        'cloud_cover': each(10.0),
        'wind_speed_10m': each(18.0),
        'wind_direction_10m': each(90.0),
        'surface_pressure': each(1013.0),
        'weathercode': each(0),
      },
    });
  }

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
    status = 200;
    emptyHours = false;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion.insert(
            id: 's1',
            name: 'Site',
            createdAt: now,
            updatedAt: now,
            latitude: const Value(12.5),
            longitude: const Value(-68.25),
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diveDateTime: DateTime.utc(2024, 6, 15, 10).millisecondsSinceEpoch,
            createdAt: now,
            updatedAt: now,
            siteId: const Value('s1'),
            windSpeed: const Value(1.0),
            airTemp: const Value(19.0),
          ),
        );
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<bool> fetch({required bool replace}) async {
    final container = ProviderContainer(
      overrides: [
        diveRepositoryProvider.overrideWithValue(repository),
        weatherHttpClientProvider.overrideWithValue(
          MockClient((_) async => http.Response(payload(), status)),
        ),
      ],
    );
    addTearDown(container.dispose);
    final dive = (await repository.getDiveById('d1'))!;
    return container.read(diveWeatherFetchProvider)(
      dive,
      here,
      replace: replace,
    );
  }

  Future<Dive> row() =>
      (db.select(db.dives)..where((t) => t.id.equals('d1'))).getSingle();

  test('a fill writes only the empty columns', () async {
    expect(await fetch(replace: false), isTrue);
    final stored = await row();
    expect(stored.windSpeed, 1.0);
    expect(stored.airTemp, 19.0);
    expect(stored.humidity, 70.0);
    expect(stored.cloudCover, CloudCover.clear.name);
  });

  test(
    'a replace overwrites the weather but not the air temperature',
    () async {
      expect(await fetch(replace: true), isTrue);
      final stored = await row();
      expect(stored.windSpeed, 5.0);
      expect(stored.airTemp, 19.0);
      expect(stored.humidity, 70.0);
      expect(stored.weatherSource, WeatherSource.openMeteo.name);
    },
  );

  test('a replace keeps the words of a diver who described the '
      'weather', () async {
    // The read card shows them only while the source is manual.
    await (db.update(db.dives)..where((t) => t.id.equals('d1'))).write(
      DivesCompanion(
        weatherDescription: const Value('Flat calm'),
        weatherSource: Value(WeatherSource.manual.name),
      ),
    );

    expect(await fetch(replace: true), isTrue);
    final stored = await row();
    expect(stored.windSpeed, 5.0);
    expect(stored.weatherDescription, 'Flat calm');
    expect(stored.weatherSource, WeatherSource.manual.name);
    expect(stored.weatherFetchedAt, isNotNull);
  });

  test('what is worked out from the dive is built again when its weather was '
      'written', () async {
    // The write re-stamps the dive after the save's own refresh.
    for (final replace in [false, true]) {
      final refreshes = recordDerivedRefreshes();
      await fetch(replace: replace);
      expect(refreshes.summaries, [
        {'d1'},
      ]);
      expect(refreshes.metrics, refreshes.summaries);
    }

    status = 500;
    final refreshes = recordDerivedRefreshes();
    await fetch(replace: true);
    expect(refreshes.summaries, isEmpty);
  });

  test('an hour the archive has no values for replaces nothing', () async {
    // The archive answers for the last days with empty hours: a replace
    // would clear the old site's weather and stamp it as fetched.
    emptyHours = true;
    expect(await fetch(replace: true), isFalse);
    final stored = await row();
    expect(stored.windSpeed, 1.0);
    expect(stored.weatherSource, isNull);
    expect(stored.weatherFetchedAt, isNull);
  });

  test('an archive that cannot answer writes nothing', () async {
    status = 500;
    expect(await fetch(replace: true), isFalse);
    expect(await fetch(replace: false), isFalse);
    final stored = await row();
    expect(stored.windSpeed, 1.0);
    expect(stored.humidity, isNull);
  });
}
