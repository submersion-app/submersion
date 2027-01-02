import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    show GeoPoint;
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/data/services/site_weather_service.dart';
import 'package:submersion/features/weather/data/services/weather_service.dart';

import '../../../../helpers/derived_refresh_recorder.dart';
import '../../../../helpers/test_database.dart';

String _payload({bool empty = false}) {
  final times = [
    for (var h = 0; h < 24; h++)
      '2024-06-15T${h.toString().padLeft(2, '0')}:00',
  ];
  List<num?> all(num value) => [for (var _ in times) empty ? null : value];
  return jsonEncode({
    'hourly': {
      'time': times,
      'temperature_2m': all(27),
      'relative_humidity_2m': all(70),
      'precipitation': all(0),
      'cloud_cover': all(10),
      'wind_speed_10m': all(18),
      'wind_direction_10m': all(90),
      'surface_pressure': all(1013),
      'weathercode': all(0),
    },
  });
}

/// Issue #6273: the dives whose weather follows their site, and replacing it.
void main() {
  const here = GeoPoint(46.5, 7.5);
  late AppDatabase db;
  late DiveRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final id in ['s1', 's2']) {
      await db
          .into(db.diveSites)
          .insert(
            DiveSitesCompanion.insert(
              id: id,
              name: 'Site $id',
              createdAt: now,
              updatedAt: now,
              latitude: const Value(46.5),
              longitude: const Value(7.5),
            ),
          );
    }
  });

  tearDown(tearDownTestDatabase);

  Future<void> insertDive(
    String id, {
    String siteId = 's1',
    int day = 15,
    DivesCompanion extra = const DivesCompanion(),
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          extra.copyWith(
            id: Value(id),
            siteId: Value(siteId),
            diveDateTime: Value(
              DateTime.utc(2024, 6, day, 10).millisecondsSinceEpoch,
            ),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  const fetched = DivesCompanion(
    windSpeed: Value(1),
    airTemp: Value(12),
    weatherSource: Value('openMeteo'),
  );

  Future<Dive> stored(String id) =>
      (db.select(db.dives)..where((t) => t.id.equals(id))).getSingle();

  SiteWeatherService service(http.Client client) => SiteWeatherService(
    diveRepository: repository,
    conditions: BulkConditionsService(
      diveRepository: repository,
      weatherService: WeatherService(client: client),
      requestDelay: Duration.zero,
    ),
    requestTimeout: const Duration(milliseconds: 200),
  );

  http.Client answering(String body) =>
      MockClient((_) async => http.Response(body, 200));

  test('lists the logged dives at the site and which have a fix', () async {
    await insertDive('old', day: 1);
    await insertDive('new', day: 20);
    await insertDive('elsewhere', siteId: 's2');
    await insertDive(
      'planned',
      extra: const DivesCompanion(isPlanned: Value(true)),
    );
    await insertDive(
      'own-fix',
      day: 5,
      extra: const DivesCompanion(
        exitLatitude: Value(1),
        exitLongitude: Value(2),
      ),
    );
    // Half a fix is none.
    await insertDive(
      'half-fix',
      day: 10,
      extra: const DivesCompanion(entryLatitude: Value(1)),
    );

    final dives = await service(answering('')).divesAt('s1');

    expect(
      [for (final d in dives) (d.id, d.hasOwnFix)],
      [('new', false), ('half-fix', false), ('own-fix', true), ('old', false)],
    );
  });

  test('has what is worked out from the replaced dives built again', () async {
    await insertDive('d1', extra: fetched);
    final moved = service(answering(_payload()));
    final refreshes = recordDerivedRefreshes();

    final result = await moved.replace(
      's1',
      await moved.divesAt('s1'),
      position: here,
    );

    expect(result.filled, 1);
    expect(refreshes.summaries, [
      {'d1'},
    ]);
    expect(refreshes.metrics, refreshes.summaries);
  });

  test('keeps to the given diver', () async {
    await insertDive('d1');
    expect(
      await service(answering('')).divesAt('s1', diverId: 'someone'),
      isEmpty,
    );
  });

  test('tells fetched weather from the diver\'s own and from none', () async {
    await insertDive('fetched', day: 3, extra: fetched);
    await insertDive(
      'typed',
      day: 2,
      extra: const DivesCompanion(
        windSpeed: Value(1),
        weatherSource: Value('manual'),
      ),
    );
    await insertDive('empty', day: 1);

    final dives = await service(answering('')).divesAt('s1');

    expect([for (final d in dives) d.isFetched], [true, false, false]);
    expect([for (final d in dives) d.hasGap], [true, true, true]);
  });

  const complete = DivesCompanion(
    windSpeed: Value(1),
    windDirection: Value('north'),
    cloudCover: Value('clear'),
    precipitation: Value('none'),
    humidity: Value(70),
    weatherCode: Value(0),
    airTemp: Value(12),
    surfacePressure: Value(1.013),
  );

  test('any one empty weather field is a gap, none is not', () async {
    final missing = {
      'wind speed': complete.copyWith(windSpeed: const Value(null)),
      'wind direction': complete.copyWith(windDirection: const Value(null)),
      'cloud cover': complete.copyWith(cloudCover: const Value(null)),
      'precipitation': complete.copyWith(precipitation: const Value(null)),
      'humidity': complete.copyWith(humidity: const Value(null)),
      'weather code': complete.copyWith(weatherCode: const Value(null)),
      'air temperature': complete.copyWith(airTemp: const Value(null)),
      'pressure': complete.copyWith(surfacePressure: const Value(null)),
    };
    await insertDive('complete', extra: complete);
    for (final MapEntry(:key, :value) in missing.entries) {
      await insertDive(key, extra: value);
    }

    final dives = await service(answering('')).divesAt('s1');

    expect(
      {for (final d in dives) d.id: d.hasGap},
      {'complete': false, for (final id in missing.keys) id: true},
    );
  });

  test('any one fetched value a replace writes counts as fetched, the air '
      'temperature and pressure alone do not', () async {
    const source = DivesCompanion(weatherSource: Value('openMeteo'));
    final holding = {
      'wind speed': source.copyWith(windSpeed: const Value(1)),
      'wind direction': source.copyWith(windDirection: const Value('north')),
      'cloud cover': source.copyWith(cloudCover: const Value('clear')),
      'precipitation': source.copyWith(precipitation: const Value('none')),
      'humidity': source.copyWith(humidity: const Value(70)),
      'weather code': source.copyWith(weatherCode: const Value(0)),
    };
    await insertDive(
      'only filled',
      extra: source.copyWith(
        airTemp: const Value(12),
        surfacePressure: const Value(1.013),
      ),
    );
    for (final MapEntry(:key, :value) in holding.entries) {
      await insertDive(key, extra: value);
    }

    final dives = await service(answering('')).divesAt('s1');

    expect(
      {for (final d in dives) d.id: d.isFetched},
      {'only filled': false, for (final id in holding.keys) id: true},
    );
  });

  test('replaces the weather and keeps the air temperature', () async {
    await insertDive('d1', extra: fetched);
    final sut = service(answering(_payload()));

    final result = await sut.replace(
      's1',
      await sut.divesAt('s1'),
      position: here,
    );

    expect((result.filled, result.total), (1, 1));
    final dive = await stored('d1');
    expect(dive.windSpeed, closeTo(5, 0.01)); // 18 km/h
    expect(dive.airTemp, 12);
  });

  test('an archive without values clears nothing', () async {
    await insertDive('d1', extra: fetched);
    final sut = service(answering(_payload(empty: true)));

    final result = await sut.replace(
      's1',
      await sut.divesAt('s1'),
      position: here,
    );

    expect((result.filled, result.unavailable), (0, 1));
    expect((await stored('d1')).windSpeed, 1);
  });

  test('writes nothing for a position the site has left again', () async {
    await insertDive('d1', extra: fetched);
    final sut = service(
      MockClient((_) async {
        await (db.update(db.diveSites)..where((t) => t.id.equals('s1'))).write(
          const DiveSitesCompanion(latitude: Value(10)),
        );
        return http.Response(_payload(), 200);
      }),
    );

    final result = await sut.replace(
      's1',
      await sut.divesAt('s1'),
      position: here,
    );

    expect((result.filled, result.changedMeanwhile), (0, 1));
    expect((await stored('d1')).windSpeed, 1);
  });

  for (final (what, change) in [
    (
      'without coordinates',
      const DiveSitesCompanion(latitude: Value(null), longitude: Value(null)),
    ),
    ('at another position', const DiveSitesCompanion(latitude: Value(10))),
  ]) {
    test('asks for nothing when the site is $what by then, also for a dive '
        'with its own fix', () async {
      await insertDive(
        'd1',
        extra: fetched.copyWith(
          entryLatitude: const Value(1),
          entryLongitude: const Value(2),
        ),
      );
      var requests = 0;
      final sut = service(
        MockClient((_) async {
          requests++;
          return http.Response(_payload(), 200);
        }),
      );
      final dives = await sut.divesAt('s1');
      await (db.update(
        db.diveSites,
      )..where((t) => t.id.equals('s1'))).write(change);

      final result = await sut.replace('s1', dives, position: here);

      expect(requests, 0);
      expect((result.filled, result.changedMeanwhile, result.total), (0, 1, 1));
      expect((await stored('d1')).windSpeed, 1);
    });
  }

  test('a weather edit made meanwhile wins', () async {
    await insertDive('d1', extra: fetched);
    final sut = service(
      MockClient((_) async {
        await (db.update(db.dives)..where((t) => t.id.equals('d1'))).write(
          const DivesCompanion(windSpeed: Value(3)),
        );
        return http.Response(_payload(), 200);
      }),
    );

    final result = await sut.replace(
      's1',
      await sut.divesAt('s1'),
      position: here,
    );

    expect((result.filled, result.changedMeanwhile), (0, 1));
    expect((await stored('d1')).windSpeed, 3);
  });

  // What the editor leaves when a description is typed on fetched weather:
  // the source turns manual, the values and the fetch time stay.
  const described = DivesCompanion(
    windSpeed: Value(1),
    weatherSource: Value('manual'),
    weatherFetchedAt: Value(1718445600),
    weatherDescription: Value('Flat calm'),
  );

  test('weather the diver described is still fetched weather, and their '
      'words keep showing after a replace', () async {
    await insertDive('d1', extra: described);
    final sut = service(answering(_payload()));
    final dives = await sut.divesAt('s1');
    expect(dives.single.isFetched, isTrue);

    final result = await sut.replace('s1', dives, position: here);

    expect(result.filled, 1);
    final dive = await stored('d1');
    expect(dive.windSpeed, closeTo(5, 0.01));
    expect(dive.weatherDescription, 'Flat calm');
    // The read card shows stored words only beside a source that is not
    // Open-Meteo.
    expect(dive.weatherSource, 'manual');
    expect(dive.weatherFetchedAt, greaterThan(1718445600));
  });

  test('without words to keep, a replaced dive is Open-Meteo\'s', () async {
    await insertDive(
      'd1',
      extra: described.copyWith(weatherDescription: const Value('  ')),
    );
    final sut = service(answering(_payload()));

    await sut.replace('s1', await sut.divesAt('s1'), position: here);

    expect((await stored('d1')).weatherSource, 'openMeteo');
  });

  for (final (what, respond) in <(String, Future<http.Response> Function())>[
    ('there is no connection', () async => throw http.ClientException('off')),
    ('the server is down', () async => http.Response('', 503)),
    ('the server limits requests', () async => http.Response('', 429)),
    ('no answer comes in time', () => Completer<http.Response>().future),
  ]) {
    test('when $what, the dives can be run again', () async {
      await insertDive('d1', day: 15, extra: fetched);
      await insertDive('same-day', day: 15, extra: fetched);
      await insertDive('d2', day: 14, extra: fetched);
      var requests = 0;
      var online = false;
      final sut = service(
        MockClient((_) async {
          requests++;
          return online ? http.Response(_payload(), 200) : respond();
        }),
      );
      final dives = await sut.divesAt('s1');
      var done = 0;

      final result = await sut.replace(
        's1',
        dives,
        position: here,
        onProgress: (p) => done = p.completed,
      );

      expect((result.unreached, result.unavailable, result.filled), (3, 0, 0));
      expect((result.processed, done, result.cancelled), (3, 3, false));
      expect(result.retryIds, {'d1', 'same-day', 'd2'});
      // A day that failed is not asked for again by its next dive.
      expect(requests, 2);

      online = true;
      final again = await sut.replace('s1', dives, position: here);
      expect((again.filled, again.unreached), (3, 0));
      expect(again.retryIds, isEmpty);
    });
  }

  test('a day the archive does not reach is not worth another run', () async {
    await insertDive('d1', extra: fetched);
    final sut = service(MockClient((_) async => http.Response('', 400)));

    final result = await sut.replace(
      's1',
      await sut.divesAt('s1'),
      position: here,
    );

    expect((result.unavailable, result.unreached), (1, 0));
    expect(result.retryIds, isEmpty);
  });

  test('a cancelled run keeps the rest', () async {
    await insertDive('d1', day: 15, extra: fetched);
    await insertDive('d2', day: 14, extra: fetched);
    final sut = service(answering(_payload()));
    var done = 0;

    final result = await sut.replace(
      's1',
      await sut.divesAt('s1'),
      position: here,
      onProgress: (p) => done = p.completed,
      isCancelled: () => done == 1,
    );

    expect(result.cancelled, isTrue);
    expect((result.filled, result.processed, result.total), (1, 1, 2));
    expect(result.retryIds, {'d2'});
    expect((await stored('d2')).windSpeed, 1);
  });
}
