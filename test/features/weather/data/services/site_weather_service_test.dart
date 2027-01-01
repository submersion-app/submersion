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
    expect((await stored('d2')).windSpeed, 1);
  });
}
