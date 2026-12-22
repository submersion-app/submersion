import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../helpers/test_database.dart';

/// Replacing a dive's weather with the weather at its new site (#5427).
void main() {
  late DiveRepository repository;
  late AppDatabase db;
  final fetchedAt = DateTime.utc(2024, 5, 1, 12);
  final entry = DateTime.utc(2024, 5, 1, 9);

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> insertDive(
    String id, {
    DivesCompanion weather = const DivesCompanion(),
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diveDateTime: entry.millisecondsSinceEpoch,
            createdAt: now,
            updatedAt: now,
            windSpeed: weather.windSpeed,
            windDirection: weather.windDirection,
            cloudCover: weather.cloudCover,
            precipitation: weather.precipitation,
            humidity: weather.humidity,
            weatherCode: weather.weatherCode,
            weatherSource: weather.weatherSource,
            weatherFetchedAt: weather.weatherFetchedAt,
            weatherDescription: weather.weatherDescription,
            airTemp: weather.airTemp,
            surfacePressure: weather.surfacePressure,
          ),
        );
  }

  Future<Dive> readRow(String id) =>
      (db.select(db.dives)..where((t) => t.id.equals(id))).getSingle();

  const stored = DivesCompanion(
    windSpeed: Value(1.5),
    windDirection: Value('north'),
    cloudCover: Value('overcast'),
    precipitation: Value('rain'),
    humidity: Value(90.0),
    weatherCode: Value(61),
    weatherSource: Value('manual'),
    weatherDescription: Value('My own words'),
    airTemp: Value(19.0),
    surfacePressure: Value(0.98),
  );

  // The weather [stored] holds, as the fetch that replaces it saw it.
  const storedWeather = (
    windSpeed: 1.5,
    windDirection: 'north',
    cloudCover: 'overcast',
    precipitation: 'rain',
    humidity: 90.0,
    weatherCode: 61,
    weatherConditions: null,
  );
  const noWeather = (
    windSpeed: null,
    windDirection: null,
    cloudCover: null,
    precipitation: null,
    humidity: null,
    weatherCode: null,
    weatherConditions: null,
  );

  test('overwrites the weather with every value the fetch returned', () async {
    await insertDive('d1', weather: stored);

    final wrote = await repository.replaceDiveConditions(
      'd1',
      fetchedFor: (siteId: null, entryTime: entry),
      replacing: storedWeather,
      windSpeed: 5.5,
      windDirection: CurrentDirection.southEast,
      cloudCover: CloudCover.clear,
      precipitation: Precipitation.none,
      humidity: 60.0,
      weatherCode: 0,
      airTemp: 29.5,
      surfacePressure: 1.011,
      source: WeatherSource.openMeteo,
      fetchedAt: fetchedAt,
    );

    expect(wrote, isTrue);
    final row = await readRow('d1');
    expect(row.windSpeed, 5.5);
    expect(row.windDirection, CurrentDirection.southEast.name);
    expect(row.cloudCover, CloudCover.clear.name);
    expect(row.precipitation, Precipitation.none.name);
    expect(row.humidity, 60.0);
    expect(row.weatherCode, 0);
    expect(row.weatherSource, WeatherSource.openMeteo.name);
    expect(row.weatherFetchedAt, fetchedAt.millisecondsSinceEpoch ~/ 1000);
  });

  test('keeps air temperature, pressure and the description', () async {
    await insertDive('d1', weather: stored);

    await repository.replaceDiveConditions(
      'd1',
      fetchedFor: (siteId: null, entryTime: entry),
      replacing: storedWeather,
      windSpeed: 5.5,
      airTemp: 29.5,
      surfacePressure: 1.011,
      source: WeatherSource.openMeteo,
      fetchedAt: fetchedAt,
    );

    final row = await readRow('d1');
    expect(row.airTemp, 19.0);
    expect(row.surfacePressure, 0.98);
    expect(row.weatherDescription, 'My own words');
  });

  test('fills air temperature and pressure when they are empty', () async {
    await insertDive('d1');

    await repository.replaceDiveConditions(
      'd1',
      fetchedFor: (siteId: null, entryTime: entry),
      replacing: noWeather,
      airTemp: 29.5,
      surfacePressure: 1.011,
      source: WeatherSource.openMeteo,
      fetchedAt: fetchedAt,
    );

    final row = await readRow('d1');
    expect(row.airTemp, 29.5);
    expect(row.surfacePressure, 1.011);
  });

  test('a value the fetch did not return is cleared, not kept', () async {
    // Replace means the new site's weather: a column the archive had
    // nothing for must not keep the old site's value under the new stamp.
    await insertDive('d1', weather: stored);

    await repository.replaceDiveConditions(
      'd1',
      fetchedFor: (siteId: null, entryTime: entry),
      replacing: storedWeather,
      windSpeed: 5.5,
      source: WeatherSource.openMeteo,
      fetchedAt: fetchedAt,
    );

    final row = await readRow('d1');
    expect(row.windSpeed, 5.5);
    expect(row.windDirection, isNull);
    expect(row.cloudCover, isNull);
    expect(row.precipitation, isNull);
    expect(row.humidity, isNull);
    expect(row.weatherCode, isNull);
  });

  test('a dive moved to another site meanwhile writes nothing', () async {
    await insertDive('d1', weather: stored);

    final wrote = await repository.replaceDiveConditions(
      'd1',
      fetchedFor: (siteId: 'site-b', entryTime: entry),
      replacing: storedWeather,
      windSpeed: 5.5,
      source: WeatherSource.openMeteo,
      fetchedAt: fetchedAt,
    );

    expect(wrote, isFalse);
    final row = await readRow('d1');
    expect(row.windSpeed, 1.5);
    expect(row.weatherSource, 'manual');
  });

  test('a dive whose entry time changed meanwhile writes nothing', () async {
    await insertDive('d1', weather: stored);

    final wrote = await repository.replaceDiveConditions(
      'd1',
      fetchedFor: (
        siteId: null,
        entryTime: entry.add(const Duration(hours: 1)),
      ),
      replacing: storedWeather,
      windSpeed: 5.5,
      source: WeatherSource.openMeteo,
      fetchedAt: fetchedAt,
    );

    expect(wrote, isFalse);
    expect((await readRow('d1')).windSpeed, 1.5);
  });

  test('a weather edit saved while the fetch ran is kept', () async {
    // The diver saved the move with Replace, then edited the wind at the
    // same site before the archive answered: the edit is the newer word.
    await insertDive('d1', weather: stored);
    await (db.update(db.dives)..where((t) => t.id.equals('d1'))).write(
      const DivesCompanion(windSpeed: Value(3.0)),
    );

    final wrote = await repository.replaceDiveConditions(
      'd1',
      fetchedFor: (siteId: null, entryTime: entry),
      replacing: storedWeather,
      windSpeed: 5.5,
      weatherCode: 0,
      source: WeatherSource.openMeteo,
      fetchedAt: fetchedAt,
    );

    expect(wrote, isFalse);
    final row = await readRow('d1');
    expect(row.windSpeed, 3.0);
    expect(row.weatherCode, 61);
    expect(row.weatherSource, 'manual');
  });

  test(
    'a change to a column it does not replace still lets it write',
    () async {
      // Air temperature is only ever filled, so an edit to it is no reason
      // to refuse the new site's wind and sky.
      await insertDive('d1', weather: stored);
      await (db.update(db.dives)..where((t) => t.id.equals('d1'))).write(
        const DivesCompanion(airTemp: Value(21.0)),
      );

      final wrote = await repository.replaceDiveConditions(
        'd1',
        fetchedFor: (siteId: null, entryTime: entry),
        replacing: storedWeather,
        windSpeed: 5.5,
        airTemp: 29.5,
        source: WeatherSource.openMeteo,
        fetchedAt: fetchedAt,
      );

      expect(wrote, isTrue);
      final row = await readRow('d1');
      expect(row.windSpeed, 5.5);
      expect(row.airTemp, 21.0);
    },
  );

  test('a dive that is gone writes nothing', () async {
    final wrote = await repository.replaceDiveConditions(
      'missing',
      fetchedFor: (siteId: null, entryTime: entry),
      replacing: noWeather,
      windSpeed: 5.5,
      source: WeatherSource.openMeteo,
      fetchedAt: fetchedAt,
    );

    expect(wrote, isFalse);
  });
}
