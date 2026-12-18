import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// Issue #5578: a dive's weather conditions ride on the Dive entity as a
/// set, stored as one JSON column that round-trips through both row
/// mappers, and an empty set is stored as null.
void main() {
  late DiveRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  domain.Dive makeDive({Set<WeatherCondition> conditions = const {}}) =>
      domain.Dive(
        id: '',
        dateTime: DateTime.utc(2026, 11, 27, 10),
        weatherConditions: conditions,
      );

  Future<String?> storedColumn(String id) async {
    final AppDatabase db = DatabaseService.instance.database;
    final row = await db
        .customSelect(
          'SELECT weather_conditions FROM dives WHERE id = ?',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    return row.readNullable<String>('weather_conditions');
  }

  test('create and read back {fog, storm}', () async {
    final created = await repository.createDive(
      makeDive(conditions: {WeatherCondition.storm, WeatherCondition.fog}),
    );
    expect((await repository.getDiveById(created.id))!.weatherConditions, {
      WeatherCondition.fog,
      WeatherCondition.storm,
    });
    expect(await storedColumn(created.id), '["fog","storm"]');
    expect((await repository.getAllDives()).single.weatherConditions, {
      WeatherCondition.fog,
      WeatherCondition.storm,
    });
  });

  test('update to empty writes null', () async {
    final created = await repository.createDive(
      makeDive(conditions: {WeatherCondition.haze}),
    );
    await repository.updateDive(created.copyWith(weatherConditions: const {}));
    expect(
      (await repository.getDiveById(created.id))!.weatherConditions,
      isEmpty,
    );
    expect(await storedColumn(created.id), isNull);
  });

  test('a dive with none reads back empty', () async {
    final created = await repository.createDive(makeDive());
    expect(
      (await repository.getDiveById(created.id))!.weatherConditions,
      isEmpty,
    );
    expect(await storedColumn(created.id), isNull);
  });

  test('copyWith keeps the set unless given one, and equality sees it', () {
    final dive = makeDive(conditions: {WeatherCondition.thunderstorm});
    expect(dive.copyWith().weatherConditions, {WeatherCondition.thunderstorm});
    expect(dive, isNot(makeDive()));
    expect(dive, makeDive(conditions: {WeatherCondition.thunderstorm}));
  });
}
