import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/agent_access/data/writes/conditions_fetch_fields.dart';
import 'package:submersion/features/weather/domain/entities/weather_data.dart';

import '../../../../helpers/test_database.dart';

/// Issue #5578: the agent's fetch_conditions writes the Fog and Thunderstorm
/// a forecast code implies, with the app's fill and replace rules.
void main() {
  late AppDatabase db;
  final fetchedAt = DateTime.utc(2024, 5, 1, 12);

  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  Future<Dive> row({
    String? conditions,
    int? weatherCode,
    String? cloudCover,
  }) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diveDateTime: 0,
            createdAt: 0,
            updatedAt: 0,
            weatherConditions: Value(conditions),
            weatherCode: Value(weatherCode),
            cloudCover: Value(cloudCover),
          ),
        );
    return (db.select(db.dives)..where((t) => t.id.equals('d1'))).getSingle();
  }

  test('a fill adds Fog beside the code it writes', () async {
    final fields = conditionsFetchFields(
      await row(conditions: '["storm"]'),
      const WeatherData(weatherCode: 45),
      refetch: false,
      fetchedAt: fetchedAt,
    )!;
    expect(fields['weather_code'], 45);
    expect(fields['weather_conditions'], ['fog', 'storm']);
  });

  test('a fill adds nothing on a dive whose sky the diver set', () async {
    final fields = conditionsFetchFields(
      await row(cloudCover: 'clear'),
      const WeatherData(weatherCode: 45),
      refetch: false,
      fetchedAt: fetchedAt,
    )!;
    expect(fields.containsKey('weather_conditions'), isFalse);
  });

  test('a refetch swaps the old code\'s conditions for the new', () async {
    final fields = conditionsFetchFields(
      await row(weatherCode: 45, conditions: '["fog","haze"]'),
      const WeatherData(weatherCode: 95),
      refetch: true,
      fetchedAt: fetchedAt,
    )!;
    expect(fields['weather_conditions'], ['haze', 'thunderstorm']);
  });

  test('a refetch names no conditions when they stay the same', () async {
    final fields = conditionsFetchFields(
      await row(conditions: '["haze"]'),
      const WeatherData(weatherCode: 3),
      refetch: true,
      fetchedAt: fetchedAt,
    )!;
    expect(fields.containsKey('weather_conditions'), isFalse);
  });
}
