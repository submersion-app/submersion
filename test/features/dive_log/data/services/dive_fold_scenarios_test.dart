import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// A Dive Lab scenario is kept on the dive it was saved on, and that dive's
/// delete cascades it away. A merge or a combine deletes the dives it folds,
/// so their scenarios move to the dive that stays, along the combined
/// timeline as their sightings do, and an undo puts them back.
void main() {
  late AppDatabase db;
  late DiveRepository diveRepo;

  setUp(() async {
    db = await setUpTestDatabase();
    diveRepo = DiveRepository();
    final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
    expect(fk.data.values.first, 1);
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'diver1',
            name: 'Test Diver',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> seedDive(
    String id, {
    required DateTime entry,
    int runtimeMin = 30,
    double depth = 18,
  }) async {
    await diveRepo.createDive(
      domain.Dive(
        id: id,
        diverId: 'diver1',
        dateTime: entry,
        entryTime: entry,
        runtime: Duration(minutes: runtimeMin),
        maxDepth: depth,
        profile: [
          const domain.DiveProfilePoint(timestamp: 0, depth: 0),
          domain.DiveProfilePoint(timestamp: runtimeMin * 30, depth: depth),
          domain.DiveProfilePoint(timestamp: runtimeMin * 60, depth: 0),
        ],
      ),
    );
  }

  Future<void> seedScenario(
    String id, {
    required String diveId,
    required int branchSeconds,
  }) => db
      .into(db.diveScenarios)
      .insert(
        DiveScenariosCompanion.insert(
          id: id,
          diveId: diveId,
          name: 'What if $id',
          branchSeconds: branchSeconds,
          interventionsJson: '{"formatVersion":1,"interventions":[]}',
          createdAt: 1000,
          updatedAt: 1000,
        ),
      );

  Future<Map<String, (String, int)>> scenarios() async => {
    for (final r in await db.select(db.diveScenarios).get())
      r.id: (r.diveId, r.branchSeconds),
  };

  Future<String?> scenarioClock(String id) async => (await (db.select(
    db.diveScenarios,
  )..where((t) => t.id.equals(id))).getSingle()).hlc;

  group('a merge', () {
    test('moves each dive scenario to the merged dive along the merged '
        'timeline, and its undo puts them back', () async {
      await seedDive('a', entry: DateTime.utc(2026, 7, 1, 9));
      await seedDive('b', entry: DateTime.utc(2026, 7, 1, 10), runtimeMin: 20);
      await seedScenario('lab-a', diveId: 'a', branchSeconds: 600);
      await seedScenario('lab-b', diveId: 'b', branchSeconds: 300);

      final merge = DiveMergeService(diveRepo);
      final outcome = await merge.apply(['a', 'b']);
      final mergedId = outcome.mergedDive.id;

      // b entered the water an hour after a.
      expect(await scenarios(), {
        'lab-a': (mergedId, 600),
        'lab-b': (mergedId, 3600 + 300),
      });
      expect(await scenarioClock('lab-b'), isNotNull);

      await merge.undo(outcome.snapshot);

      expect(await scenarios(), {'lab-a': ('a', 600), 'lab-b': ('b', 300)});
    });

    test('its undo keeps an edit made on the merged dive since, the branch '
        'point moved back by the segment offset', () async {
      await seedDive('a', entry: DateTime.utc(2026, 7, 1, 9));
      await seedDive('b', entry: DateTime.utc(2026, 7, 1, 10), runtimeMin: 20);
      await seedScenario('lab-b', diveId: 'b', branchSeconds: 300);
      final merge = DiveMergeService(diveRepo);
      final outcome = await merge.apply(['a', 'b']);
      // The diver moves the branch point 2 minutes later and renames it.
      await (db.update(
        db.diveScenarios,
      )..where((t) => t.id.equals('lab-b'))).write(
        const DiveScenariosCompanion(
          branchSeconds: Value(3600 + 420),
          name: Value('Later switch'),
        ),
      );

      await merge.undo(outcome.snapshot);

      expect(await scenarios(), {'lab-b': ('b', 420)});
      final row = await (db.select(
        db.diveScenarios,
      )..where((t) => t.id.equals('lab-b'))).getSingle();
      expect(row.name, 'Later switch');
    });
  });

  group('a combine', () {
    Future<void> seedSource(String diveId, String computerId) async {
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion.insert(
              id: computerId,
              name: computerId,
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
        DivesCompanion(computerId: Value(computerId)),
      );
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: 'src-$diveId',
              diveId: diveId,
              importedAt: DateTime.utc(2026, 7, 1),
              createdAt: DateTime.utc(2026, 7, 1),
            ).copyWith(
              isPrimary: const Value(true),
              computerId: Value(computerId),
            ),
          );
    }

    test("moves the folded dive's scenario to the target by its offset, "
        "keeps the target's own, and its undo puts both back", () async {
      await seedDive('t', entry: DateTime.utc(2026, 7, 1, 9));
      await seedSource('t', 'comp-t');
      await seedDive('s', entry: DateTime.utc(2026, 7, 1, 9, 1));
      await seedSource('s', 'comp-s');
      await seedScenario('lab-t', diveId: 't', branchSeconds: 500);
      await seedScenario('lab-s', diveId: 's', branchSeconds: 400);

      final service = DiveConsolidationService(diveRepo);
      final outcome = await service.apply(
        targetDiveId: 't',
        secondaryDiveIds: ['s'],
      );
      final offset =
          (await (db.select(db.diveDataSources)..where(
                    (r) => r.diveId.equals('t') & r.computerId.equals('comp-s'),
                  ))
                  .getSingle())
              .timeOffsetSeconds ??
          0;
      expect(offset, 60);

      expect(await scenarios(), {
        'lab-t': ('t', 500),
        'lab-s': ('t', 400 + offset),
      });
      expect(await scenarioClock('lab-s'), isNotNull);

      await service.undo(outcome.snapshot);

      expect(await scenarios(), {'lab-t': ('t', 500), 'lab-s': ('s', 400)});
    });
  });
}
