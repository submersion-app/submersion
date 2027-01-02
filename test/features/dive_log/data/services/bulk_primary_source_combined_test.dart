import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/bulk_primary_source_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_series.dart';
import 'package:submersion/features/dive_log/domain/services/primary_source_choices.dart';

import '../../../../helpers/test_database.dart';

/// Set primary source on dives made with Combine, which keep one source row
/// and one profile per half and mark no row primary (issue #6318).
void main() {
  late AppDatabase db;
  final start = DateTime.utc(2026, 5, 7, 14).millisecondsSinceEpoch;

  /// A 20 minute stretch at [depth]; its average is 0.9 times that.
  List<ProfileSample> square(double depth) => [
    const ProfileSample(timestamp: 0, depth: 0),
    ProfileSample(timestamp: 120, depth: depth),
    ProfileSample(timestamp: 1080, depth: depth),
    const ProfileSample(timestamp: 1200, depth: 0),
  ];

  Future<void> addSource(
    String diveId,
    String computerId, {
    required int startMs,
    required bool primary,
    required double depth,
    required double temp,
    required double cns,
    bool reportsMaxDepth = true,
  }) async {
    final id = '$diveId-$computerId';
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: id,
            diveId: diveId,
            computerId: Value(computerId),
            isPrimary: Value(primary),
            maxDepth: Value(reportsMaxDepth ? depth : null),
            duration: const Value(1200),
            waterTemp: Value(temp),
            cns: Value(cns),
            otu: const Value(10),
            entryTime: Value(DateTime.fromMillisecondsSinceEpoch(startMs)),
            exitTime: Value(
              DateTime.fromMillisecondsSinceEpoch(startMs + 1200 * 1000),
            ),
            importedAt: DateTime.utc(2026),
            createdAt: DateTime.utc(2026),
          ),
        );
    await ProfileSeriesRepository().insertSeries(
      diveId: diveId,
      computerId: computerId,
      sourceId: id,
      isPrimary: primary,
      samples: square(depth),
      now: 1000,
    );
  }

  /// One half: 'file' recorded [depth] and, [withDc], 'dc' 1 m more, which
  /// its source row says only if [dcReportsMaxDepth].
  Future<void> addHalf(
    String id, {
    required int startMs,
    required double depth,
    required double temp,
    bool withDc = true,
    bool dcReportsMaxDepth = true,
  }) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diveDateTime: startMs,
            entryTime: Value(startMs),
            exitTime: Value(startMs + 1200 * 1000),
            runtime: const Value(1200),
            maxDepth: Value(depth),
            waterTemp: Value(temp),
            cnsEnd: const Value(5),
            createdAt: startMs,
            updatedAt: startMs,
          ),
        );
    await addSource(
      id,
      'file',
      startMs: startMs,
      primary: true,
      depth: depth,
      temp: temp,
      cns: 5,
    );
    if (withDc) {
      await addSource(
        id,
        'dc',
        startMs: startMs,
        primary: false,
        depth: depth + 1,
        temp: temp + 2,
        cns: depth,
        reportsMaxDepth: dcReportsMaxDepth,
      );
    }
  }

  /// Two halves [gapSeconds] apart, 20 m then [secondDepth], combined into
  /// one dive.
  Future<String> combined({
    bool withDc = true,
    int gapSeconds = 600,
    double secondDepth = 12,
    bool secondReportsMaxDepth = true,
  }) async {
    await addHalf('h1', startMs: start, depth: 20, temp: 18, withDc: withDc);
    await addHalf(
      'h2',
      startMs: start + (1200 + gapSeconds) * 1000,
      depth: secondDepth,
      temp: 16,
      withDc: withDc,
      dcReportsMaxDepth: secondReportsMaxDepth,
    );
    final outcome = await DiveMergeService(
      DiveRepository(),
    ).apply(['h1', 'h2']);
    return outcome.mergedDive.id;
  }

  setUp(() async {
    db = await setUpTestDatabase();
    for (final id in ['file', 'dc']) {
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion.insert(
              id: id,
              name: id,
              createdAt: start,
              updatedAt: start,
            ),
          );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<Dive> dive(String id) =>
      (db.select(db.dives)..where((t) => t.id.equals(id))).getSingle();

  Future<List<ProfileSeries>> live(String id) async => [
    for (final s in await ProfileSeriesRepository().getSeriesForDive(id))
      if (s.isPrimary) s,
  ];

  PrimarySourceChoice? choiceOf(List<PrimarySourceChoice> all, String id) =>
      all.where((c) => c.computerId == id).firstOrNull;

  Future<void> switchTo(String diveId, String computerId) async {
    final service = BulkPrimarySourceService(DiveRepository());
    final choice = choiceOf(await service.choices({diveId}), computerId)!;
    final result = await service.apply(choice.switches);
    expect(result.switched, [diveId]);
  }

  test('a dive combined from two halves of one computer has nothing to switch '
      'to', () async {
    final id = await combined(withDc: false);

    final choices = await BulkPrimarySourceService(
      DiveRepository(),
    ).choices({id});

    expect(choices, isEmpty);
  });

  test('the computer a combined dive shows counts as its primary', () async {
    final id = await combined();

    final choices = await BulkPrimarySourceService(
      DiveRepository(),
    ).choices({id});

    expect([for (final c in choices) c.computerId], ['dc']);
    expect(choiceOf(choices, 'dc')!.switches, hasLength(1));
  });

  test('a combined dive shows both halves of the computer it switches to, '
      'with the figures of both', () async {
    final id = await combined();

    await switchTo(id, 'dc');

    final series = await live(id);
    expect([for (final s in series) s.computerId], ['dc', 'dc']);
    expect(series.first.summary.startTimestamp, 0);
    expect(series.last.summary.startTimestamp, 1800);
    final row = await dive(id);
    expect(row.maxDepth, 21);
    expect(row.avgDepth, closeTo((21 + 13) / 2 * 0.9, 0.01));
    expect(row.runtime, 3000);
    // The coldest, the CNS the last half ended on, and the whole dose.
    expect(row.waterTemp, 18);
    expect(row.cnsEnd, 12);
    expect(row.otu, 20);
    // 18 minutes of each half, and none of the time between them.
    expect(row.bottomTime, 2160);
  });

  test('halves that meet at one second are both shown', () async {
    final id = await combined(gapSeconds: 0);

    await switchTo(id, 'dc');

    final series = await live(id);
    expect({for (final s in series) s.sourceId}, hasLength(2));
    expect([for (final s in series) s.computerId], ['dc', 'dc']);
    expect(series.first.summary.endTimestamp, 1200);
    expect(series.last.summary.startTimestamp, 1200);
    expect((await dive(id)).runtime, 2400);
  });

  test('a half whose source reports no maximum depth counts with the deepest '
      'sample of its profile', () async {
    final id = await combined(secondDepth: 30, secondReportsMaxDepth: false);

    await switchTo(id, 'dc');

    expect((await dive(id)).maxDepth, 31);
  });

  test('switching back gives a combined dive its own figures again', () async {
    final id = await combined();
    final before = await dive(id);

    await switchTo(id, 'dc');
    await switchTo(id, 'file');

    final row = await dive(id);
    expect(row.maxDepth, before.maxDepth);
    // The Combine averaged both computers' samples; this is the file's own.
    expect(row.avgDepth, closeTo((20 + 12) / 2 * 0.9, 0.01));
    expect(row.runtime, before.runtime);
    expect(row.bottomTime, before.bottomTime);
    expect(row.waterTemp, before.waterTemp);
    expect(row.handSetFields, before.handSetFields);
    expect([for (final s in await live(id)) s.computerId], ['file', 'file']);
  });

  test('undo gives a combined dive back both halves it showed', () async {
    final id = await combined();
    final before = await dive(id);
    final service = BulkPrimarySourceService(DiveRepository());
    final choice = choiceOf(await service.choices({id}), 'dc')!;

    final result = await service.apply(choice.switches);
    expect(await service.undo(result), isTrue);

    final row = await dive(id);
    expect(row.maxDepth, before.maxDepth);
    expect(row.avgDepth, before.avgDepth);
    expect(row.cnsEnd, before.cnsEnd);
    expect([for (final s in await live(id)) s.computerId], ['file', 'file']);
  });

  test("the dive page's switch shows both halves too", () async {
    final id = await combined();
    final sources = await (db.select(
      db.diveDataSources,
    )..where((t) => t.diveId.equals(id) & t.computerId.equals('dc'))).get();

    await DiveRepository().setPrimaryDataSource(
      diveId: id,
      computerReadingId: sources.last.id,
    );

    expect(await live(id), hasLength(2));
    expect((await dive(id)).maxDepth, 21);
  });

  test('a value corrected on a combined dive before marks existed stays, and '
      'the rest is switched', () async {
    final id = await combined();
    await db.customStatement('UPDATE dives SET water_temp = 22');

    await switchTo(id, 'dc');

    final row = await dive(id);
    expect(row.waterTemp, 22);
    expect(row.maxDepth, 21);
    expect(row.handSetFields, '["waterTemp"]');
  });
}
