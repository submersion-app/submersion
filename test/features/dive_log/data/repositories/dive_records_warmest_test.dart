import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/services/derived_metrics_service.dart';

import '../../../../helpers/test_database.dart';

/// Issue #5579: a dive that warms with depth stores the surface reading as
/// its water temperature (the coldest reading), so the Warmest dive record
/// never found it. The record ranks by the water the dive was spent in.
void main() {
  late AppDatabase db;
  late DiveRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  final now = DateTime(2026, 6, 1).millisecondsSinceEpoch;

  Future<void> insertDive(
    String id, {
    required DateTime date,
    double? waterTemp,
  }) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diveDateTime: Value(asWallClockUtc(date).millisecondsSinceEpoch),
            maxDepth: const Value(20),
            waterTemp: Value(waterTemp),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<void> insertInWaterTemp(String diveId, double? celsius) async {
    await db
        .into(db.diveDerivedMetricsRows)
        .insert(
          DiveDerivedMetricsRowsCompanion(
            diveId: Value(diveId),
            engineVersion: const Value(DerivedMetricsService.version),
            sourceUpdatedAt: Value(now),
            computedAt: Value(now),
            inWaterTempC: Value(celsius),
          ),
        );
  }

  test('a dive spent in a warm layer below cool water is warmest', () async {
    // Stored at 29 C, the entry reading; half an hour was spent at 35 C.
    await insertDive('lake', date: DateTime(2026, 3, 1), waterTemp: 29);
    await insertInWaterTemp('lake', 35);
    // An ordinary tropical dive, warmer than the lake's stored reading.
    await insertDive('reef', date: DateTime(2026, 4, 1), waterTemp: 30);
    await insertInWaterTemp('reef', 30);

    final records = await repository.getRecords();

    expect(records.warmestDive!.diveId, 'lake');
    expect(records.warmestDive!.waterTemp, 35);
  });

  test('the coldest dive still ranks by the coldest reading', () async {
    await insertDive('lake', date: DateTime(2026, 3, 1), waterTemp: 29);
    await insertInWaterTemp('lake', 35);
    await insertDive('reef', date: DateTime(2026, 4, 1), waterTemp: 30);
    await insertInWaterTemp('reef', 30);

    final records = await repository.getRecords();

    expect(records.coldestDive!.diveId, 'lake');
    expect(records.coldestDive!.waterTemp, 29);
  });

  test('a dive with no in-water temperature keeps its stored one', () async {
    // No profile, or not swept yet: the stored temperature still competes.
    await insertDive('manual', date: DateTime(2026, 3, 1), waterTemp: 31);
    await insertDive('swept', date: DateTime(2026, 4, 1), waterTemp: 27);
    await insertInWaterTemp('swept', 28);
    await insertDive('noTemp', date: DateTime(2026, 5, 1), waterTemp: 26);
    await insertInWaterTemp('noTemp', null);

    final records = await repository.getRecords();

    expect(records.warmestDive!.diveId, 'manual');
    expect(records.warmestDive!.waterTemp, 31);
  });

  test('a stored temperature warmer than the profile is kept', () async {
    // Entered by hand over a computer that under-reads: the record never
    // reads colder than the dive's own page.
    await insertDive('edited', date: DateTime(2026, 3, 1), waterTemp: 32);
    await insertInWaterTemp('edited', 27);
    await insertDive('reef', date: DateTime(2026, 4, 1), waterTemp: 29);
    await insertInWaterTemp('reef', 30);

    final records = await repository.getRecords();

    expect(records.warmestDive!.diveId, 'edited');
    expect(records.warmestDive!.waterTemp, 32);
  });

  test('a dive with no temperature at all is never warmest', () async {
    await insertDive('none', date: DateTime(2026, 3, 1));

    final records = await repository.getRecords();

    expect(records.warmestDive, isNull);
  });

  test('getPersonalRecordIds picks the same warmest dive', () async {
    await insertDive('lake', date: DateTime(2026, 3, 1), waterTemp: 29);
    await insertInWaterTemp('lake', 35);
    await insertDive('reef', date: DateTime(2026, 4, 1), waterTemp: 30);

    final ids = await repository.getPersonalRecordIds();

    expect(ids.warmestId, 'lake');
    expect(ids.coldestId, 'lake');
  });

  test('the records follow the derived metrics table', () {
    expect(DiveRepository.recordsTickTables, contains('dive_derived_metrics'));
    expect(
      DiveRepository.recordsTickTables,
      containsAll(DiveRepository.statisticsTickTables),
    );
  });
}
