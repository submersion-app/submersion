import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/trip_cost_dive_identity.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// The cost line a dive used (issue #5959) follows it through a combine or a
/// consolidation, and Undo puts it back.
void main() {
  late AppDatabase db;
  late DiveRepository diveRepo;

  setUp(() async {
    db = await setUpTestDatabase();
    diveRepo = DiveRepository();
    for (final sql in [
      "INSERT INTO divers (id, name, created_at, updated_at) "
          "VALUES ('d', 'D', 0, 0)",
      "INSERT INTO trips (id, name, start_date, end_date, created_at, "
          "updated_at) VALUES ('t', 'Red Sea', 0, 0, 0, 0)",
      for (final id in ['A', 'B'])
        "INSERT INTO trip_costs (id, trip_id, diver_id, kind, quantity, "
            "unit_amount, status, dives_each, created_at, updated_at) "
            "VALUES ('$id', 't', 'd', 'divePackage', 1, 400, 'paid', 10, 0, 0)",
    ]) {
      await db.customStatement(sql);
    }
  });
  tearDown(tearDownTestDatabase);

  Future<void> dive(String id, int hour) => diveRepo.createDive(
    domain.Dive(
      id: id,
      diverId: 'd',
      dateTime: DateTime(2026, 9, 3, hour),
      entryTime: DateTime(2026, 9, 3, hour),
      runtime: const Duration(minutes: 30),
      maxDepth: 12,
    ),
  );

  Future<void> put(String diveId, String costId) => db
      .into(db.tripCostDives)
      .insertOnConflictUpdate(
        TripCostDivesCompanion.insert(
          id: tripCostDiveId(diveId),
          tripCostId: costId,
          diveId: diveId,
          createdAt: 0,
        ),
      );

  Future<Map<String, String>> links() async => {
    for (final r in await db.select(db.tripCostDives).get())
      r.diveId: r.tripCostId,
  };

  Future<bool> tombstoned(String diveId) async =>
      (await (db.select(db.deletionLog)..where(
                (t) =>
                    t.entityType.equals('tripCostDives') &
                    t.recordId.equals(tripCostDiveId(diveId)),
              ))
              .get())
          .isNotEmpty;

  test("a combined dive takes its first segment's package, and Undo puts "
      'each back', () async {
    await dive('a', 9);
    await dive('b', 10);
    await dive('c', 11);
    await put('b', 'B');
    await put('c', 'A');
    final service = DiveMergeService(diveRepo);

    final outcome = await service.apply(['c', 'a', 'b']);
    final merged = outcome.mergedDive.id;

    expect(await links(), {merged: 'B'});
    expect(await tombstoned('b'), isTrue);
    expect(await tombstoned('c'), isTrue);
    final pending = await db
        .customSelect(
          "SELECT record_id FROM sync_records WHERE entity_type = "
          "'tripCostDives' AND sync_status = 'pending'",
        )
        .get();
    expect(
      pending.map((r) => r.read<String>('record_id')),
      contains(tripCostDiveId(merged)),
    );

    await service.undo(outcome.snapshot);

    expect(await links(), {'b': 'B', 'c': 'A'});
    expect(await tombstoned('b'), isFalse);
    expect(await tombstoned('c'), isFalse);
    expect(await tombstoned(merged), isTrue);
  });

  test('a consolidation target keeps its own package, and Undo puts the '
      "other dive's back", () async {
    await dive('target', 9);
    await dive('second', 9);
    await put('target', 'A');
    await put('second', 'B');
    final service = DiveConsolidationService(diveRepo);

    final outcome = await service.apply(
      targetDiveId: 'target',
      secondaryDiveIds: ['second'],
    );
    expect(await links(), {'target': 'A'});
    expect(await tombstoned('second'), isTrue);

    await service.undo(outcome.snapshot);
    expect(await links(), {'target': 'A', 'second': 'B'});
    expect(await tombstoned('target'), isFalse);
  });

  test('a target with no package takes the folded one, and Undo takes it '
      'off again', () async {
    await dive('target', 9);
    await dive('second', 9);
    await put('second', 'B');
    final service = DiveConsolidationService(diveRepo);

    final outcome = await service.apply(
      targetDiveId: 'target',
      secondaryDiveIds: ['second'],
    );
    expect(await links(), {'target': 'B'});

    await service.undo(outcome.snapshot);
    expect(await links(), {'second': 'B'});
    expect(await tombstoned('target'), isTrue);
  });

  test('Undo leaves the target on a line the diver has since moved it '
      'to', () async {
    await dive('target', 9);
    await dive('second', 9);
    await put('second', 'B');
    final service = DiveConsolidationService(diveRepo);
    final outcome = await service.apply(
      targetDiveId: 'target',
      secondaryDiveIds: ['second'],
    );
    await put('target', 'A');

    await service.undo(outcome.snapshot);
    expect(await links(), {'target': 'A', 'second': 'B'});
  });

  test('Undo skips a package deleted since', () async {
    await dive('a', 9);
    await dive('b', 10);
    await put('a', 'A');
    final service = DiveMergeService(diveRepo);
    final outcome = await service.apply(['a', 'b']);
    await (db.delete(db.tripCosts)..where((t) => t.id.equals('A'))).go();

    await service.undo(outcome.snapshot);
    expect(await links(), isEmpty);
  });
}
