import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/services/derived_metrics_service.dart';

import '../../../../helpers/test_database.dart';

/// Issue #5663: a dive whose stored water temperature is empty shows its
/// profile minimum as Min Temp on its page (issue #5273), but the Coldest
/// dive record read the stored value alone and never considered it.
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

  Future<void> insertProfileMinimum(String diveId, double? celsius) async {
    await db
        .into(db.diveDerivedMetricsRows)
        .insert(
          DiveDerivedMetricsRowsCompanion(
            diveId: Value(diveId),
            engineVersion: const Value(DerivedMetricsService.version),
            sourceUpdatedAt: Value(now),
            computedAt: Value(now),
            profileMinTempC: Value(celsius),
          ),
        );
  }

  test('a dive with only a profile temperature can be coldest', () async {
    await insertDive('profileOnly', date: DateTime(2026, 3, 1));
    await insertProfileMinimum('profileOnly', 4);
    await insertDive('stored', date: DateTime(2026, 4, 1), waterTemp: 9);

    final records = await repository.getRecords();

    expect(records.coldestDive!.diveId, 'profileOnly');
    expect(records.coldestDive!.waterTemp, 4);
  });

  test('a stored temperature is what the record ranks by', () async {
    // The page shows the stored value when there is one, so the record does
    // too, even when the profile dips lower.
    await insertDive('stored', date: DateTime(2026, 3, 1), waterTemp: 9);
    await insertProfileMinimum('stored', 3);
    await insertDive('other', date: DateTime(2026, 4, 1), waterTemp: 6);

    final records = await repository.getRecords();

    expect(records.coldestDive!.diveId, 'other');
    expect(records.coldestDive!.waterTemp, 6);
  });

  test('a dive with no temperature at all is never coldest', () async {
    await insertDive('none', date: DateTime(2026, 3, 1));
    await insertProfileMinimum('none', null);

    final records = await repository.getRecords();

    expect(records.coldestDive, isNull);
  });

  test('getPersonalRecordIds picks the same coldest dive', () async {
    await insertDive('profileOnly', date: DateTime(2026, 3, 1));
    await insertProfileMinimum('profileOnly', 4);
    await insertDive('stored', date: DateTime(2026, 4, 1), waterTemp: 9);

    final ids = await repository.getPersonalRecordIds();

    expect(ids.coldestId, 'profileOnly');
  });
}
