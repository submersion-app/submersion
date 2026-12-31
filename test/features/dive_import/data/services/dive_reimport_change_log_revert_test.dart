import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// A resync from the original file reverted from the change log puts the
/// dive's profile and pressure series back as they were, and takes away the
/// ones it wrote (issue #5518), as a re-parse's revert does (issue #4848).
void main() {
  late AppDatabase db;
  late DiveReimportService service;
  final repository = ChangeLogRepository();

  setUp(() async {
    db = await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 5000);
    service = DiveReimportService(db: db);
    await insertDiver(db, 'me');
    await insertDive(db, 'dive', diverId: 'me');
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  /// The file's source, its cylinder, and the profile and pressure curve
  /// the first import wrote: deeper and fuller than the resync's.
  Future<void> seedImportedDive() async {
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-file',
            diveId: 'dive',
            isPrimary: const Value(true),
            importedAt: DateTime.utc(2026, 1, 15, 10),
            createdAt: DateTime.utc(2026, 1, 15, 10),
          ),
        );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'tank-a',
            diveId: 'dive',
            tankOrder: const Value(0),
            startPressure: const Value(210),
          ),
        );
    await ProfileSeriesRepository(database: db).insertSeries(
      diveId: 'dive',
      sourceId: 'src-file',
      isPrimary: true,
      samples: const [
        ProfileSample(timestamp: 0, depth: 0),
        ProfileSample(timestamp: 300, depth: 40),
        ProfileSample(timestamp: 600, depth: 0),
      ],
      now: 1000,
    );
    await TankPressureRepository(database: db).replaceTankSeriesForTanks(
      'dive',
      [
        (
          tankId: 'tank-a',
          sourceId: 'src-file',
          computerId: null,
          samples: const [
            (timestamp: 0, pressure: 210.0),
            (timestamp: 600, pressure: 70.0),
          ],
        ),
      ],
    );
  }

  /// The resync's parse: a shallower profile with its own pressures.
  const fileData = {
    'maxDepth': 20.0,
    'tanks': [
      {'order': 0, 'startPressure': 200.0},
    ],
    'profile': [
      {
        'timestamp': 0,
        'depth': 0.0,
        'allTankPressures': [
          {'tankIndex': 0, 'pressure': 200.0},
        ],
      },
      {
        'timestamp': 60,
        'depth': 20.0,
        'allTankPressures': [
          {'tankIndex': 0, 'pressure': 180.0},
        ],
      },
      {
        'timestamp': 1200,
        'depth': 20.0,
        'allTankPressures': [
          {'tankIndex': 0, 'pressure': 90.0},
        ],
      },
      {'timestamp': 1500, 'depth': 3.0},
    ],
  };

  /// Settles what the setup wrote, so the log holds only the resync.
  Future<void> forget() async {
    await repository.settleAll();
    await clearLog(db);
    await db.customStatement('DELETE FROM change_log_operations');
  }

  const columns = {
    'dive_profile_series':
        'id, computer_id, source_id, is_primary, is_edit, sample_count, '
        'start_timestamp, end_timestamp, max_depth, samples',
    'dive_profile_series_history':
        'series_id, parent_series_id, root_series_id, content_hash, '
        'revision_kind',
    'tank_pressure_series':
        'id, tank_id, computer_id, source_id, sample_count, samples',
  };

  Future<List<Map<String, Object?>>> rows(String table) async => [
    for (final row
        in await db
            .customSelect('SELECT ${columns[table]} FROM $table ORDER BY 1')
            .get())
      row.data,
  ];

  /// The dive's profile series, their lineage and its pressure curves.
  Future<List<List<Map<String, Object?>>>> series() async => [
    for (final table in columns.keys) await rows(table),
  ];

  Future<List<String>> resyncOperations() async {
    await repository.settleAll();
    return [
      for (final row
          in await db
              .customSelect(
                'SELECT id FROM change_log_operations WHERE label = ?',
                variables: [Variable.withString(ChangeLogLabels.resync)],
              )
              .get())
        row.read<String>('id'),
    ];
  }

  Future<void> revert(String operationId) async {
    final revert = ChangeLogRevertService(afterDiveWrites: (_) {});
    await revert.execute(await revert.planOperation(operationId));
  }

  Future<void> resync() async {
    final result = await service.applyReimport(
      diveId: 'dive',
      diveData: fileData,
      now: DateTime.utc(2026, 9, 3),
    );
    expect(result.updated, isTrue);
  }

  /// A safety review stored for the dive's current profile.
  Future<void> storeReview() => db
      .into(db.diveSafetyReviews)
      .insert(
        DiveSafetyReviewsCompanion.insert(
          diveId: 'dive',
          engineVersion: 1,
          reviewedAt: 2000,
        ),
      );

  Future<bool> hasReview() async =>
      await (db.select(
        db.diveSafetyReviews,
      )..where((t) => t.diveId.equals('dive'))).getSingleOrNull() !=
      null;

  test('a resync drops the stored safety review so it recomputes', () async {
    await seedImportedDive();
    await storeReview();

    await resync();

    expect(await hasReview(), isFalse);
  });

  test('reverting a resync drops the safety review computed for the '
      'resynced profile', () async {
    await seedImportedDive();
    await forget();
    await resync();
    // The dive page recomputed the review against the resynced profile.
    await storeReview();

    await revert((await resyncOperations()).single);

    expect(await hasReview(), isFalse);
    await repository.settleAll();
    final logged = await db
        .customSelect(
          "SELECT COUNT(*) AS c FROM change_log_events "
          "WHERE table_name = 'dive_safety_reviews'",
        )
        .getSingle();
    expect(logged.read<int>('c'), 0);
  });

  test('reverting the revert of a resync never brings back the review '
      'computed for the old profile', () async {
    await seedImportedDive();
    await forget();
    await resync();
    final operationId = (await resyncOperations()).single;
    await revert(operationId);
    // The dive page recomputed the review against the restored profile.
    await storeReview();

    await repository.settleAll();
    final undo = await db
        .customSelect(
          'SELECT id FROM change_log_operations WHERE revert_of_id = ?',
          variables: [Variable.withString(operationId)],
        )
        .getSingle();
    await revert(undo.read<String>('id'));

    expect(await hasReview(), isFalse);
  });

  test('reverting a resync that kept the profile but rewrote the gradient '
      'factors drops the safety review', () async {
    await seedImportedDive();
    // A second computer: the file's source no longer owns the profile, so
    // the resync rewrites only the primary's dive row.
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-other',
            diveId: 'dive',
            isPrimary: const Value(false),
            importedAt: DateTime.utc(2026, 1, 15, 10),
            createdAt: DateTime.utc(2026, 1, 15, 10),
          ),
        );
    await (db.update(db.dives)..where((t) => t.id.equals('dive'))).write(
      const DivesCompanion(
        gradientFactorLow: Value(30),
        gradientFactorHigh: Value(70),
      ),
    );
    await forget();
    final profileBefore = await series();

    final result = await service.applyReimport(
      diveId: 'dive',
      diveData: {
        ...fileData,
        'gradientFactorLow': 40,
        'gradientFactorHigh': 85,
      },
      now: DateTime.utc(2026, 9, 3),
    );
    expect(result.profilePreserved, isTrue);
    expect(await series(), profileBefore);
    // The dive page recomputed the review against the resynced factors.
    await storeReview();

    await revert((await resyncOperations()).single);

    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals('dive'))).getSingle();
    expect((dive.gradientFactorLow, dive.gradientFactorHigh), (30, 70));
    expect(await hasReview(), isFalse);
  });

  test('reverting an edit that leaves the profile alone keeps the safety '
      'review', () async {
    await seedImportedDive();
    await forget();
    await ChangeLogScope.bulk(
      db,
      label: ChangeLogLabels.bulkEdit,
      body: () => (db.update(db.dives)..where((t) => t.id.equals('dive')))
          .write(const DivesCompanion(notes: Value('Edited'))),
    );
    await storeReview();
    await repository.settleAll();
    final edit = await db
        .customSelect(
          'SELECT id FROM change_log_operations WHERE label = ?',
          variables: [Variable.withString(ChangeLogLabels.bulkEdit)],
        )
        .getSingle();

    await revert(edit.read<String>('id'));

    expect(await hasReview(), isTrue);
  });

  test('files a resync under one entry of its own', () async {
    await seedImportedDive();
    await forget();

    await resync();

    expect(await resyncOperations(), hasLength(1));
  });

  test('reverting a resync restores the old profile and pressure series '
      'and removes the new ones', () async {
    await seedImportedDive();
    await forget();
    final before = await series();

    await resync();
    expect(await series(), isNot(before));

    await revert((await resyncOperations()).single);

    expect(await series(), before);
  });

  test('reverting the revert puts the resynced series back', () async {
    await seedImportedDive();
    await forget();
    final before = await series();

    await resync();
    final resynced = await series();
    final operationId = (await resyncOperations()).single;
    await revert(operationId);
    expect(await series(), before);

    await repository.settleAll();
    final undo = await db
        .customSelect(
          'SELECT id FROM change_log_operations WHERE revert_of_id = ?',
          variables: [Variable.withString(operationId)],
        )
        .getSingle();
    await revert(undo.read<String>('id'));

    expect(await series(), resynced);
  });
}
