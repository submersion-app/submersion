import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';

/// A profile attached to a dive before #2002 left its computer no source
/// row. The download still counts that computer as a second source (its
/// series tells it), and so must a re-parse of the other computer: the
/// sourceless computer's events and pressures have no raw data to rebuild
/// them from.
void main() {
  late AppDatabase db;
  late ReparseService service;
  late ProfileSeriesRepository profileSeries;
  final nowMs = DateTime.utc(2026, 1, 15, 10, 0).millisecondsSinceEpoch;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    service = ReparseService(db: db);
    profileSeries = ProfileSeriesRepository(
      database: db,
      syncRepository: SyncRepository(database: db),
    );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(nowMs),
            notes: const Value(''),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    for (final id in ['comp-a', 'comp-b']) {
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion(
              id: Value(id),
              name: Value(id),
              createdAt: Value(nowMs),
              updatedAt: Value(nowMs),
            ),
          );
    }
    final at = DateTime.fromMillisecondsSinceEpoch(nowMs);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-a'),
            diveId: const Value('dive-1'),
            computerId: const Value('comp-a'),
            isPrimary: const Value(true),
            sourceFormat: const Value('dive_computer'),
            rawData: Value(Uint8List.fromList([1, 2, 3])),
            importedAt: Value(at),
            createdAt: Value(at),
          ),
        );
  });

  tearDown(() => db.close());

  Future<String> insertSeries({
    String? sourceId,
    required String? computerId,
    required bool isPrimary,
    bool? isEdit,
  }) => profileSeries.insertSeries(
    diveId: 'dive-1',
    sourceId: sourceId,
    computerId: computerId,
    isPrimary: isPrimary,
    isEdit: isEdit,
    samples: const [
      ProfileSample(timestamp: 0, depth: 0.0),
      ProfileSample(timestamp: 60, depth: 25.0),
    ],
    now: 1000,
  );

  Future<void> reparse() => service.applyParsedUpdate(
    diveId: 'dive-1',
    sourceRowId: 'src-a',
    parsed: pigeon.ParsedDive(
      fingerprint: 'fp',
      dateTimeYear: 2026,
      dateTimeMonth: 1,
      dateTimeDay: 15,
      dateTimeHour: 10,
      dateTimeMinute: 0,
      dateTimeSecond: 0,
      maxDepthMeters: 12.0,
      avgDepthMeters: 8.0,
      durationSeconds: 3000,
      samples: [
        pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0.0),
        pigeon.ProfileSample(timeSeconds: 30, depthMeters: 12.0),
      ],
      tanks: [],
      gasMixes: [],
      events: [],
    ),
    descriptorVendor: 'Shearwater',
    descriptorProduct: 'Perdix',
    descriptorModel: 42,
    libdivecomputerVersion: '0.8.0',
  );

  test(
    'a re-parse keeps the events of a computer with no source row',
    () async {
      await insertSeries(
        sourceId: 'src-a',
        computerId: 'comp-a',
        isPrimary: true,
      );
      await insertSeries(computerId: 'comp-b', isPrimary: false);
      await db
          .into(db.diveProfileEvents)
          .insert(
            DiveProfileEventsCompanion.insert(
              id: 'ev-b',
              diveId: 'dive-1',
              timestamp: 90,
              eventType: 'ascentRateWarning',
              computerId: const Value('comp-b'),
              createdAt: 0,
            ),
          );

      await reparse();

      final events = await db.select(db.diveProfileEvents).get();
      expect(events.map((e) => e.id), contains('ev-b'));
    },
  );

  test('a re-parse of the primary source leaves the profile the diver chose '
      'as the only live one', () async {
    // The diver picked the sourceless computer's profile, so the primary
    // source's own recording sits demoted beneath it.
    await insertSeries(
      sourceId: 'src-a',
      computerId: 'comp-a',
      isPrimary: false,
    );
    final chosen = await insertSeries(computerId: 'comp-b', isPrimary: true);

    await reparse();

    final live = [
      for (final s in await profileSeries.getIdentitiesForDive('dive-1'))
        if (s.isPrimary) s.id,
    ];
    expect(live, [chosen]);
  });

  group('once the re-parsed source\'s computer was deleted', () {
    // The delete strips the computer from the source row and from the
    // series it wrote, which still names the source.
    Future<void> deleteComputerA() => db.customStatement(
      "UPDATE dive_data_sources SET computer_id = NULL WHERE id = 'src-a'",
    );

    Future<void> insertEvent(String id, String? computerId) => db
        .into(db.diveProfileEvents)
        .insert(
          DiveProfileEventsCompanion.insert(
            id: id,
            diveId: 'dive-1',
            timestamp: 90,
            eventType: 'ascentRateWarning',
            computerId: Value(computerId),
            createdAt: 0,
          ),
        );

    test('a re-parse keeps the events of another computer with no source '
        'row', () async {
      await deleteComputerA();
      await insertSeries(sourceId: 'src-a', computerId: null, isPrimary: true);
      await insertSeries(computerId: 'comp-b', isPrimary: false);
      await insertEvent('ev-b', 'comp-b');

      await reparse();

      final events = await db.select(db.diveProfileEvents).get();
      expect(events.map((e) => e.id), contains('ev-b'));
    });

    test('a re-parse keeps the events of a recording that names no source '
        'and no computer beside the source\'s own', () async {
      // Both computers deleted: the other one's recording kept no trace of
      // where it came from, while this source's names it.
      await deleteComputerA();
      await insertSeries(
        sourceId: 'src-a',
        computerId: null,
        isPrimary: true,
        isEdit: false,
      );
      await insertSeries(computerId: null, isPrimary: false, isEdit: false);
      await insertEvent('ev-other', null);

      await reparse();

      final events = await db.select(db.diveProfileEvents).get();
      expect(events.map((e) => e.id), contains('ev-other'));
    });

    test('a re-parse still rewrites the events when the source\'s own '
        'recording is the only one', () async {
      await deleteComputerA();
      await insertSeries(
        sourceId: 'src-a',
        computerId: null,
        isPrimary: true,
        isEdit: false,
      );
      await insertEvent('ev-stale', null);

      await reparse();

      final events = await db.select(db.diveProfileEvents).get();
      expect(events.map((e) => e.id), isNot(contains('ev-stale')));
    });
  });
}
