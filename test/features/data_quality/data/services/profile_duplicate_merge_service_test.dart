import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/data_quality/data/services/profile_duplicate_merge_service.dart';
import 'package:submersion/features/data_quality/data/services/quality_context_builder.dart';
import 'package:submersion/features/data_quality/domain/detectors/clock_offset_detector.dart';
import 'package:submersion/features/data_quality/domain/repairs/quality_repair_action.dart';
import 'package:submersion/features/data_quality/domain/detectors/duplicate_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/domain/services/dive_profile_matcher.dart';

import '../../../../helpers/profile_match_fixtures.dart';
import '../../../../helpers/test_database.dart';

/// Issue #6392: from stored dives through the detector to the bulk merge.
void main() {
  late AppDatabase db;
  late DiveRepository dives;
  late ProfileDuplicateMergeService service;

  final day = DateTime.utc(2026, 5, 3, 10);

  setUp(() async {
    db = await setUpTestDatabase();
    dives = DiveRepository();
    service = ProfileDuplicateMergeService(
      consolidation: DiveConsolidationService(dives),
    );
  });
  tearDown(tearDownTestDatabase);

  /// A dive on two computers, the second 70 minutes late and logged later.
  Future<void> logPair(int n) async {
    final at = day.add(Duration(days: n));
    await dives.createDive(
      recordedDive('first$n', at, recordDive(reefDive), model: 'Petrel 3'),
    );
    await dives.createDive(
      recordedDive(
        // Sorts before its partner, so the id cannot decide who stays.
        'a-second$n',
        at.add(const Duration(minutes: 70)),
        recordDive(reefDive, ripple: 0.2),
        model: 'Nerd 2',
      ),
    );
    for (final (id, created) in [('first$n', 1000), ('a-second$n', 2000)]) {
      await (db.update(db.dives)..where((d) => d.id.equals(id))).write(
        DivesCompanion(createdAt: Value(created)),
      );
    }
  }

  Future<List<QualityFinding>> scan() async {
    final ids = [for (final d in await db.select(db.dives).get()) d.id];
    final found = {
      for (final ctx in await QualityContextBuilder().buildAll(ids))
        for (final f in const DuplicateDetector().detect(ctx)) f.id: f,
    };
    return found.values.toList();
  }

  Future<Set<String>> ids() async => {
    for (final d in await db.select(db.dives).get()) d.id,
  };

  test(
    'the detector reports the pair once, with the clock difference',
    () async {
      await logPair(1);
      final finding = (await scan()).single;
      expect(finding.params['profileMatch'], isTrue);
      expect(finding.params['clockDiffSeconds'], closeTo(4200, 15));
      expect(finding.params['sameComputer'], isFalse);
    },
  );

  test(
    'pairs merge into the dive logged first, and Undo restores all',
    () async {
      await logPair(2);
      await logPair(1);
      final before = await ids();
      final pairs = await service.previewAll(await scan());
      expect([for (final p in pairs) p.keepDiveId], ['first1', 'first2']);
      expect(pairs.first.mergeComputer, 'Nerd 2');
      expect(pairs.first.clockDifference.inMinutes, closeTo(70, 1));

      final progress = <int>[];
      final result = await service.mergeAll(
        pairs,
        onProgress: (done, _) => progress.add(done),
      );
      expect(result.merged, hasLength(2));
      expect(result.failed, 0);
      expect(progress, [1, 2]);
      expect(await ids(), {'first1', 'first2'});

      expect(await service.undo(result), isTrue);
      expect(await ids(), before);
    },
  );

  test(
    'a merge lands where the profiles fit, not where the clocks say',
    () async {
      await dives.createDive(
        recordedDive('first', day, recordDive(reefDive), model: 'Petrel 3'),
      );
      await dives.createDive(
        // Four minutes late: near enough for a merge to trust the clock.
        recordedDive(
          'second',
          day.add(const Duration(minutes: 4)),
          recordDive(reefDive, ripple: 0.2),
          model: 'Nerd 2',
        ),
      );
      await (db.update(db.dives)..where((d) => d.id.equals('first'))).write(
        const DivesCompanion(createdAt: Value(1000)),
      );
      final result = await service.mergeAll(
        await service.previewAll(await scan()),
      );
      expect(result.merged, hasLength(1));
      final placed = (await db.select(db.diveDataSources).get())
          .where((s) => s.diveId == 'first' && !s.isPrimary)
          .single;
      expect(placed.timeOffsetSeconds, closeTo(0, 10));
    },
  );

  test('a swapped pair keeps the other dive, lined up the same way', () async {
    await dives.createDive(
      recordedDive('backup', day, recordDive(reefDive), model: 'Nerd 2'),
    );
    await (db.update(db.dives)..where((d) => d.id.equals('backup'))).write(
      const DivesCompanion(createdAt: Value(1000)),
    );
    await dives.createDive(
      // Ten minutes at the surface first, so the placement has a direction.
      recordedDive(
        'main',
        day.add(const Duration(hours: 1)),
        recordDive(reefDive, ripple: 0.2, lead: 600),
        model: 'Petrel 3',
      ),
    );
    final pair = (await service.previewAll(await scan())).single;
    expect(pair.keepDiveId, 'backup');
    expect(pair.keepComputer, 'Nerd 2');

    final swapped = pair.swapped();
    expect(swapped.keepDiveId, 'main');
    expect(swapped.keepComputer, 'Petrel 3');
    expect(swapped.mergeDiveId, 'backup');
    expect(swapped.mergeComputer, 'Nerd 2');
    expect(swapped.clockDifference, pair.clockDifference);
    expect(swapped.meanDepthDifference, pair.meanDepthDifference);

    final result = await service.mergeAll([swapped]);
    expect(result.merged, hasLength(1));
    expect(await ids(), {'main'});
    final added = (await db.select(db.diveDataSources).get()).singleWhere(
      (s) => s.diveId == 'main' && !s.isPrimary,
    );
    expect(added.timeOffsetSeconds, closeTo(600, 10));
  });

  test('a clock an hour off is the added recording\'s to correct', () async {
    await logPair(1);
    await (db.update(db.dives)..where((d) => d.id.equals('a-second1'))).write(
      DivesCompanion(
        entryTime: Value(
          day.add(const Duration(days: 1, hours: 1)).millisecondsSinceEpoch,
        ),
      ),
    );
    await service.mergeAll(await service.previewAll(await scan()));
    final ctx = (await QualityContextBuilder().buildAll(['first1'])).single;
    expect(ctx.sources, hasLength(2));
    final finding = const ClockOffsetDetector().detect(ctx).single;
    final added = ctx.sources.singleWhere((s) => !s.isPrimary);
    expect(finding.params, {'offsetHours': 1, 'sourceId': added.id});
    expect(repairOptionsFor(finding).first, isA<SourceClockShiftRepair>());
  });

  test('a pair that no longer exists is not offered', () async {
    await logPair(1);
    final findings = await scan();
    await dives.bulkDeleteDives(['a-second1']);
    expect(await service.previewAll(findings), isEmpty);
  });

  /// What a sync does to the recording of [id] while the overview is open.
  Future<void> replaceProfile(String id, List<DepthReading> readings) async {
    final dive = (await dives.getDiveById(id))!;
    await dives.bulkDeleteDives([id]);
    await dives.createDive(
      recordedDive(
        id,
        dive.entryTime!,
        readings,
        model: dive.diveComputerModel,
      ),
    );
    await (db.update(db.dives)..where((d) => d.id.equals(id))).write(
      const DivesCompanion(createdAt: Value(2000)),
    );
  }

  test('a profile replaced since the overview is not merged', () async {
    await logPair(1);
    await logPair(2);
    final pairs = await service.previewAll(await scan());
    await replaceProfile('a-second1', recordDive(wallDive));
    expect(await service.recheck(pairs), [null, pairs.last]);

    final result = await service.mergeAll(pairs);
    expect(result.failed, 1);
    expect(result.merged.single.keepDiveId, 'first2');
    expect(await ids(), {'first1', 'a-second1', 'first2'});
  });

  test('a pair that now lines up elsewhere is not merged as shown', () async {
    await logPair(1);
    final pairs = await service.previewAll(await scan());
    await replaceProfile(
      'a-second1',
      recordDive(reefDive, ripple: 0.2, lead: 600),
    );
    final result = await service.mergeAll(pairs);
    expect(result.failed, 1);
    expect(await ids(), {'first1', 'a-second1'});

    final fresh = (await service.recheck(pairs)).single!;
    expect(fresh.placementSeconds, closeTo(-600, 10));
    expect((await service.mergeAll([fresh])).merged, [fresh]);
    final added = (await db.select(db.diveDataSources).get()).singleWhere(
      (s) => s.diveId == 'first1' && !s.isPrimary,
    );
    expect(added.timeOffsetSeconds, closeTo(-600, 10));
  });

  test(
    'checking again changes nothing while the dives stay the same',
    () async {
      await logPair(1);
      await logPair(2);
      final pairs = await service.previewAll(await scan());
      final shown = [pairs.first.swapped(), pairs.last];
      expect(await service.recheck(shown), shown);
    },
  );

  test('a pair that fails leaves the others merged', () async {
    await logPair(1);
    await logPair(2);
    final pairs = await service.previewAll(await scan());
    await dives.bulkDeleteDives(['a-second1']);
    final result = await service.mergeAll(pairs);
    expect(result.failed, 1);
    expect(result.merged.single.keepDiveId, 'first2');
  });
}
