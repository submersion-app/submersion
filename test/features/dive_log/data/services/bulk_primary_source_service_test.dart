import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/bulk_primary_source_service.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/services/primary_source_choices.dart';

import '../../../../helpers/test_database.dart';

/// Fails the switch of one dive, as a broken row would.
class _FailingRepository extends Fake implements DiveRepository {
  _FailingRepository(this.failingDive);

  final String failingDive;
  final _inner = DiveRepository();

  @override
  Future<Map<String, List<DiveDataSource>>> getDataSourcesForDives(
    List<String> diveIds,
  ) => _inner.getDataSourcesForDives(diveIds);

  @override
  Future<bool> setPrimaryDataSourceKeepingHandSet({
    required String diveId,
    required String computerReadingId,
  }) => diveId == failingDive
      ? Future.error(StateError('broken'))
      : _inner.setPrimaryDataSourceKeepingHandSet(
          diveId: diveId,
          computerReadingId: computerReadingId,
        );
}

/// Sets one computer as the primary source of several dives at once (issue
/// #6318): each dive takes its figures and profile, what the diver entered
/// stays, and one Undo puts all of it back.
void main() {
  late AppDatabase db;
  final start = DateTime.utc(2026, 5, 7, 14).millisecondsSinceEpoch;

  Future<void> addSource(
    String diveId,
    String computerId, {
    required bool primary,
    required double depth,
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
            maxDepth: Value(depth),
            avgDepth: Value(depth / 2),
            entryTime: Value(DateTime.fromMillisecondsSinceEpoch(start)),
            importedAt: DateTime.utc(2026, 1, primary ? 1 : 2),
            createdAt: DateTime.utc(2026, 1, primary ? 1 : 2),
          ),
        );
    await ProfileSeriesRepository().insertSeries(
      diveId: diveId,
      computerId: computerId,
      sourceId: id,
      isPrimary: primary,
      samples: [
        const ProfileSample(timestamp: 0, depth: 0),
        ProfileSample(timestamp: 60, depth: depth),
      ],
      now: 1000,
    );
  }

  /// A dive showing 'file' at 20 m, with 'dc' at 30 m beside it.
  Future<void> addDive(String id, {bool withDc = true}) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diveDateTime: start,
            entryTime: Value(start),
            maxDepth: const Value(20),
            avgDepth: const Value(10),
            notes: const Value('Saw a turtle'),
            rating: const Value(4),
            createdAt: start,
            updatedAt: start,
          ),
        );
    await addSource(id, 'file', primary: true, depth: 20);
    if (withDc) await addSource(id, 'dc', primary: false, depth: 30);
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

  /// The computers whose profile and whose source are the dive's primary.
  Future<List<String?>> primaryOf(String id) async {
    final series = await ProfileSeriesRepository().getSeriesForDive(id);
    final sources = await (db.select(
      db.diveDataSources,
    )..where((t) => t.diveId.equals(id))).get();
    return [
      for (final s in series.where((s) => s.isPrimary)) s.computerId,
      for (final s in sources.where((s) => s.isPrimary)) s.computerId,
    ];
  }

  /// Points the database's one change log context at 'sync-op', as a sync
  /// that started meanwhile does.
  Future<void> takeContext() => db.customStatement(
    "UPDATE change_log_context SET operation_id = 'sync-op', "
    'scope_expires_at = ${DateTime.now().millisecondsSinceEpoch + 60000}',
  );

  Future<PrimarySourceChoice> dcChoice(
    BulkPrimarySourceService service,
    Set<String> ids,
  ) async =>
      (await service.choices(ids)).firstWhere((c) => c.computerId == 'dc');

  test('switches every dive with data from the computer, and one undo puts '
      'all of them back', () async {
    await addDive('d1');
    await addDive('d2');
    await addDive('d3', withDc: false);
    final service = BulkPrimarySourceService(DiveRepository());
    final choice = await dcChoice(service, {'d1', 'd2', 'd3'});
    expect(choice.withoutData, 1);

    final progress = <int>[];
    final result = await service.apply(
      choice.switches,
      onProgress: progress.add,
    );

    expect(result.switched, ['d1', 'd2']);
    expect(result.failed, 0);
    expect(result.operationId, isNotNull);
    expect(progress, [1, 2]);
    for (final id in ['d1', 'd2']) {
      final row = await dive(id);
      expect(row.maxDepth, 30);
      expect(row.notes, 'Saw a turtle');
      expect(row.rating, 4);
      expect(await primaryOf(id), ['dc', 'dc']);
    }
    expect((await dive('d3')).maxDepth, 20);

    expect(await service.undo(result), isTrue);
    for (final id in ['d1', 'd2']) {
      final row = await dive(id);
      expect(row.maxDepth, 20);
      expect(row.avgDepth, 10);
      expect(await primaryOf(id), ['file', 'file']);
    }
  });

  test('keeps a value the diver set by hand and switches the rest', () async {
    await addDive('d1');
    await db.customStatement(
      "UPDATE dives SET max_depth = 22, hand_set_fields = '[\"maxDepth\"]' "
      "WHERE id = 'd1'",
    );
    final service = BulkPrimarySourceService(DiveRepository());

    await service.apply((await dcChoice(service, {'d1'})).switches);

    final row = await dive('d1');
    expect(row.maxDepth, 22);
    expect(row.avgDepth, 15);
    expect(row.handSetFields, '["maxDepth"]');
  });

  test('keeps a value corrected before marks existed', () async {
    await addDive('d1');
    await db.customStatement('UPDATE dives SET max_depth = 25');
    final service = BulkPrimarySourceService(DiveRepository());

    await service.apply((await dcChoice(service, {'d1'})).switches);

    expect((await dive('d1')).maxDepth, 25);
  });

  test("the depths of an edit to the old source's profile do not stay with "
      'the new source', () async {
    await addDive('d1');
    // The edit replaces the file's recording and carries the dive's depths.
    await ProfileSeriesRepository().demoteAll('d1', now: 2000);
    await ProfileSeriesRepository().insertSeries(
      diveId: 'd1',
      sourceId: 'd1-file',
      isPrimary: true,
      samples: const [
        ProfileSample(timestamp: 0, depth: 0),
        ProfileSample(timestamp: 60, depth: 12),
      ],
      now: 2000,
    );
    await db.customStatement('UPDATE dives SET max_depth = 12, avg_depth = 6');
    final service = BulkPrimarySourceService(DiveRepository());

    await service.apply((await dcChoice(service, {'d1'})).switches);

    final row = await dive('d1');
    expect(row.maxDepth, 30);
    expect(row.avgDepth, 15);
  });

  test('a dive that fails is counted and the others are switched', () async {
    await addDive('d1');
    await addDive('d2');
    final service = BulkPrimarySourceService(_FailingRepository('d1'));

    final result = await service.apply(
      (await dcChoice(service, {'d1', 'd2'})).switches,
    );

    expect(result.switched, ['d2']);
    expect(result.failed, 1);
    expect((await dive('d1')).maxDepth, 20);
    expect((await dive('d2')).maxDepth, 30);
  });

  test('a source gone since the choice counts as not switched', () async {
    await addDive('d1');
    await addDive('d2');
    final service = BulkPrimarySourceService(DiveRepository());
    final switches = (await dcChoice(service, {'d1', 'd2'})).switches;
    await (db.delete(
      db.diveDataSources,
    )..where((t) => t.id.equals('d1-dc'))).go();

    final result = await service.apply(switches);

    expect(result.switched, ['d2']);
    expect(result.failed, 1);
  });

  test("a combined dive's whole-dive figures are not taken for the diver's "
      'corrections', () async {
    await addDive('d1');
    // The file recorded a second, deeper segment; the dive shows both.
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'd1-file-2',
            diveId: 'd1',
            computerId: const Value('file'),
            isPrimary: const Value(false),
            maxDepth: const Value(26),
            entryTime: Value(
              DateTime.fromMillisecondsSinceEpoch(start + 3600 * 1000),
            ),
            importedAt: DateTime.utc(2026, 1, 3),
            createdAt: DateTime.utc(2026, 1, 3),
          ),
        );
    await db.customStatement('UPDATE dives SET max_depth = 26');
    final service = BulkPrimarySourceService(DiveRepository());

    await service.apply((await dcChoice(service, {'d1'})).switches);

    expect((await dive('d1')).maxDepth, 30);
  });

  test('a writer that takes the change log over between two dives keeps none '
      'of them from the undo', () async {
    await addDive('d1');
    await addDive('d2');
    await db
        .into(db.changeLogOperations)
        .insert(
          ChangeLogOperationsCompanion.insert(
            id: 'sync-op',
            source: ChangeLogSource.sync.name,
            startedAt: 1,
            endedAt: 1,
          ),
        );
    final service = BulkPrimarySourceService(DiveRepository());

    Future<void>? taken;
    final result = await service.apply(
      (await dcChoice(service, {'d1', 'd2'})).switches,
      onProgress: (done) {
        if (done == 1) taken = takeContext();
      },
    );
    await taken;

    final syncEvents = await (db.select(
      db.changeLogEvents,
    )..where((e) => e.operationId.equals('sync-op'))).get();
    expect(syncEvents, isEmpty);
    expect(await service.undo(result), isTrue);
    for (final id in ['d1', 'd2']) {
      expect((await dive(id)).maxDepth, 20);
      expect(await primaryOf(id), ['file', 'file']);
    }
  });

  test('nothing switched leaves nothing to undo', () async {
    await addDive('d1');
    final service = BulkPrimarySourceService(_FailingRepository('d1'));

    final result = await service.apply(
      (await dcChoice(service, {'d1'})).switches,
    );

    expect(result.operationId, isNull);
    expect(result.failed, 1);
  });
}
