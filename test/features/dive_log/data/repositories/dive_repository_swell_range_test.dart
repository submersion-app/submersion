import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/ranges/metre_range.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// One swell shape per dive (issue #5197).
void main() {
  late DiveRepository repository;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  domain.Dive makeDive({double? height, double? min, double? max}) =>
      domain.Dive(
        id: '',
        dateTime: DateTime.utc(2026, 7, 1, 10),
        swellHeight: height,
        swellMinMeters: min,
        swellMaxMeters: max,
      );

  Future<Map<String, Object?>> raw(String id) async {
    final row = await db
        .customSelect(
          'SELECT swell_height, swell_min_meters, swell_max_meters '
          'FROM dives WHERE id = ?',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    return row.data;
  }

  test('a range round-trips, open ends included', () async {
    final closed = await repository.createDive(makeDive(min: 0.5, max: 1.25));
    final open = await repository.createDive(makeDive(min: 1.25));
    final under = await repository.createDive(makeDive(max: 0.1));

    expect(
      (await repository.getDiveById(closed.id))!.swellRange,
      const MetreRange(minM: 0.5, maxM: 1.25),
    );
    expect(
      (await repository.getDiveById(open.id))!.swellRange,
      const MetreRange(minM: 1.25),
    );
    expect(
      (await repository.getDiveById(under.id))!.swellRange,
      const MetreRange(maxM: 0.1),
    );
  });

  test('a height wins over a range on the same entity', () async {
    final created = await repository.createDive(
      makeDive(height: 0.8, min: 0.5, max: 1.25),
    );

    final row = await raw(created.id);
    expect(row['swell_height'], 0.8);
    expect(row['swell_min_meters'], isNull);
    expect(row['swell_max_meters'], isNull);
  });

  test('writing a height clears a stored range', () async {
    final created = await repository.createDive(makeDive(min: 0.5, max: 1.25));
    await repository.updateDive(created.copyWith(swellHeight: 0.7));

    final row = await raw(created.id);
    expect(row['swell_height'], 0.7);
    expect(row['swell_min_meters'], isNull);
    expect(row['swell_max_meters'], isNull);
  });

  test('writing a range clears a stored height', () async {
    final created = await repository.createDive(makeDive(height: 0.7));
    await repository.updateDive(
      created.copyWith(
        clearSwellHeight: true,
        swellMinMeters: 0.1,
        swellMaxMeters: 0.5,
      ),
    );

    final row = await raw(created.id);
    expect(row['swell_height'], isNull);
    expect(row['swell_min_meters'], 0.1);
    expect(row['swell_max_meters'], 0.5);
  });

  test('a dive with no swell has no range', () async {
    final created = await repository.createDive(makeDive());
    final read = (await repository.getDiveById(created.id))!;
    expect(read.swellHeight, isNull);
    expect(read.swellRange, isNull);
  });
}
