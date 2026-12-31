import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// Replace Source as DiveImportService runs it (clearSourceAndProfiles, then
/// importProfile with the role the cleared reading held): what the dive
/// keeps and what peers learn.
void main() {
  late AppDatabase db;
  late DiveComputerRepository repo;

  final start = DateTime(2026, 6, 1, 9, 0);

  setUp(() async {
    db = await setUpTestDatabase();
    repo = DiveComputerRepository();
    for (final id in const ['comp-a', 'comp-b']) {
      await db.customStatement(
        'INSERT INTO dive_computers (id, name, created_at, updated_at) '
        "VALUES (?, ?, 1, 1)",
        [id, id],
      );
    }
  });
  tearDown(() => tearDownTestDatabase());

  const points = [
    ProfilePointData(timestamp: 0, depth: 0, pressure: 200, tankIndex: 0),
    ProfilePointData(timestamp: 600, depth: 20, pressure: 150, tankIndex: 0),
    ProfilePointData(timestamp: 1200, depth: 5, pressure: 120, tankIndex: 0),
  ];

  Future<String> download(
    String computerId, {
    bool isPrimary = true,
    List<TankData> tanks = const [TankData(index: 0, o2Percent: 21)],
    int? gfLow,
    int? gfHigh,
    String? decoAlgorithm,
    String? replacing,
  }) => repo.importProfile(
    computerId: computerId,
    // Replace Source names the dive it cleared (DiveImportService).
    targetDiveId: replacing,
    profileStartTime: start,
    points: points,
    durationSeconds: 1800,
    maxDepth: 20,
    isPrimary: isPrimary,
    tanks: tanks,
    gfLow: gfLow,
    gfHigh: gfHigh,
    decoAlgorithm: decoAlgorithm,
    addMissingTanks: true,
  );

  Future<List<DiveDataSourcesData>> sources(String diveId) => (db.select(
    db.diveDataSources,
  )..where((t) => t.diveId.equals(diveId))).get();

  Future<List<DiveProfileSeriesRow>> series(String diveId) => (db.select(
    db.diveProfileSeries,
  )..where((t) => t.diveId.equals(diveId))).get();

  Future<Dive> diveRow(String diveId) =>
      (db.select(db.dives)..where((t) => t.id.equals(diveId))).getSingle();

  test('a cylinder the diver added where the new reading has one is left '
      'alone, and the reading gets its own', () async {
    final diveId = await download('comp-a');
    // The cylinders editor adds a stage: no computer, no source index, the
    // next list position.
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'stage',
            diveId: diveId,
          ).copyWith(tankOrder: const Value(1), o2Percent: const Value(50)),
        );

    final wasPrimary = await repo.clearSourceAndProfiles(
      diveId: diveId,
      computerId: 'comp-a',
    );
    // The replacing reading lists a second gas (an unused one the first
    // download omitted).
    await download(
      'comp-a',
      replacing: diveId,
      isPrimary: wasPrimary,
      tanks: const [
        TankData(index: 0, o2Percent: 21),
        TankData(index: 1, o2Percent: 32),
      ],
    );

    final stage = await (db.select(
      db.diveTanks,
    )..where((t) => t.id.equals('stage'))).getSingle();
    expect(stage.o2Percent, 50);
    expect(stage.sourceTankIndex, isNull);
    expect(stage.computerId, isNull);
    final gained = await (db.select(
      db.diveTanks,
    )..where((t) => t.sourceTankIndex.equals(1))).getSingle();
    expect(gained.id, isNot('stage'));
    expect(gained.o2Percent, 32);
  });

  group('a cylinder the diver removed', () {
    Future<String> diveWithRemovedSecondCylinder() async {
      const twoTanks = [
        TankData(index: 0, o2Percent: 21),
        TankData(index: 1, o2Percent: 50),
      ];
      final diveId = await download('comp-a', tanks: twoTanks);
      final second = await (db.select(
        db.diveTanks,
      )..where((t) => t.sourceTankIndex.equals(1))).getSingle();
      // As the cylinders editor removes one: recorded, then deleted.
      await recordRemovedCylinders(
        db,
        SyncRepository(),
        diveId: diveId,
        rows: [second],
        now: DateTime.now().millisecondsSinceEpoch,
      );
      await (db.delete(
        db.diveTanks,
      )..where((t) => t.id.equals(second.id))).go();
      return diveId;
    }

    test('is not added back by Replace Source', () async {
      final diveId = await diveWithRemovedSecondCylinder();

      final wasPrimary = await repo.clearSourceAndProfiles(
        diveId: diveId,
        computerId: 'comp-a',
      );
      await download(
        'comp-a',
        replacing: diveId,
        isPrimary: wasPrimary,
        tanks: const [
          TankData(index: 0, o2Percent: 21),
          TankData(index: 1, o2Percent: 50),
        ],
      );

      final tanks = await (db.select(
        db.diveTanks,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(tanks.map((t) => t.sourceTankIndex), [0]);
    });

    test('the replacing source is accounted for as the replaced one was, '
        'so a re-parse still adds a cylinder the computer gains', () async {
      final diveId = await diveWithRemovedSecondCylinder();
      final oldSource = (await sources(diveId)).single.id;
      expect(
        (await RemovedCylinders.read(db, diveId)).isReconciled(oldSource),
        isTrue,
      );

      final wasPrimary = await repo.clearSourceAndProfiles(
        diveId: diveId,
        computerId: 'comp-a',
      );
      await download('comp-a', replacing: diveId, isPrimary: wasPrimary);

      final newSource = (await sources(diveId)).single.id;
      expect(newSource, isNot(oldSource));
      final record = await RemovedCylinders.read(db, diveId);
      expect(record.isReconciled(newSource), isTrue);
      expect(record.removed.single.sourceTankIndex, 1);
    });
  });

  test('clearing a source tombstones its data source row', () async {
    final diveId = await download('comp-a');
    final sourceId = (await sources(diveId)).single.id;

    await repo.clearSourceAndProfiles(diveId: diveId, computerId: 'comp-a');

    final log = await db.select(db.deletionLog).get();
    expect(
      [
        for (final t in log)
          if (t.entityType == 'diveDataSources') t.recordId,
      ],
      [sourceId],
    );
  });

  group('replacing the primary of a dive with a profile edit', () {
    Future<(String diveId, String editId)> editedDive() async {
      final diveId = await download('comp-a');
      await DiveRepository().saveEditedProfile(diveId, const [
        domain.DiveProfilePoint(timestamp: 0, depth: 0),
        domain.DiveProfilePoint(timestamp: 600, depth: 18),
        domain.DiveProfilePoint(timestamp: 1200, depth: 5),
      ]);
      final edit = (await series(
        diveId,
      )).singleWhere((s) => s.isPrimary && s.computerId == null);
      expect(edit.sourceId, (await sources(diveId)).single.id);
      return (diveId, edit.id);
    }

    test('keeps the dive one primary source, which owns the edit', () async {
      final (diveId, editId) = await editedDive();

      final wasPrimary = await repo.clearSourceAndProfiles(
        diveId: diveId,
        computerId: 'comp-a',
      );
      expect(wasPrimary, isTrue);
      await download('comp-a', replacing: diveId, isPrimary: wasPrimary);

      final rows = await sources(diveId);
      expect(rows.single.isPrimary, isTrue);
      final edit = (await series(diveId)).singleWhere((s) => s.id == editId);
      expect(edit.sourceId, rows.single.id);
    });

    test('lands the fresh recording beneath the edit, which stays the one '
        'live profile', () async {
      final (diveId, editId) = await editedDive();

      final wasPrimary = await repo.clearSourceAndProfiles(
        diveId: diveId,
        computerId: 'comp-a',
      );
      await download('comp-a', replacing: diveId, isPrimary: wasPrimary);

      final all = await series(diveId);
      expect(all.where((s) => s.isPrimary).map((s) => s.id), [editId]);
      final recording = all.singleWhere((s) => s.computerId == 'comp-a');
      expect(recording.isPrimary, isFalse);
      expect(recording.sourceId, (await sources(diveId)).single.id);
    });
  });

  group('the deco settings of a secondary reading', () {
    Future<void> replaceSecondary(String diveId) async {
      final wasPrimary = await repo.clearSourceAndProfiles(
        diveId: diveId,
        computerId: 'comp-b',
      );
      expect(wasPrimary, isFalse);
      await download(
        'comp-b',
        replacing: diveId,
        isPrimary: wasPrimary,
        gfLow: 40,
        gfHigh: 85,
        decoAlgorithm: 'rgbm',
      );
    }

    test('never replace the primary computer\'s', () async {
      final diveId = await download(
        'comp-a',
        gfLow: 30,
        gfHigh: 70,
        decoAlgorithm: 'buhlmann',
      );
      await download('comp-b', isPrimary: false);

      await replaceSecondary(diveId);

      final dive = await diveRow(diveId);
      expect(dive.gradientFactorLow, 30);
      expect(dive.gradientFactorHigh, 70);
      expect(dive.decoAlgorithm, 'buhlmann');
    });

    test('fill a dive that has none', () async {
      final diveId = await download('comp-a');
      await download('comp-b', isPrimary: false);

      await replaceSecondary(diveId);

      final dive = await diveRow(diveId);
      expect(dive.gradientFactorLow, 40);
      expect(dive.gradientFactorHigh, 85);
      expect(dive.decoAlgorithm, 'rgbm');
    });
  });

  test('a reading that changes no value on the dive leaves its stamp '
      '(#5529)', () async {
    final diveId = await download(
      'comp-a',
      gfLow: 30,
      gfHigh: 70,
      decoAlgorithm: 'buhlmann',
    );
    const stamp = 1000;
    await db.customStatement(
      "UPDATE dives SET updated_at = ?, hlc = 'old-clock' WHERE id = ?",
      [stamp, diveId],
    );

    expect(await download('comp-b', isPrimary: false), diveId);

    final dive = await diveRow(diveId);
    expect(dive.updatedAt, stamp);
    expect(dive.hlc, 'old-clock');
  });
}
