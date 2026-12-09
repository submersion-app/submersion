import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_computer/data/services/dive_parser.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// A cylinder the diver removes is recorded on the dive, so a resync or
/// re-parse that still reads it does not add it back (issue #5520).
void main() {
  late AppDatabase db;
  late DiveRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(tearDownTestDatabase);

  Future<domain.Dive> createDive() => repository.createDive(
    domain.Dive(
      id: 'dive-1',
      dateTime: DateTime.utc(2026, 5, 3, 10),
      tanks: const [
        domain.DiveTank(id: 't-back', startPressure: 200),
        domain.DiveTank(id: 't-phantom', startPressure: 150, order: 1),
      ],
    ),
  );

  Future<void> addSource() => db
      .into(db.diveDataSources)
      .insert(
        DiveDataSourcesCompanion.insert(
          id: 'src-file',
          diveId: 'dive-1',
          importedAt: DateTime.utc(2026),
          createdAt: DateTime.utc(2026),
        ).copyWith(isPrimary: const Value(true)),
      );

  Future<List<DiveTank>> rows() =>
      (db.select(db.diveTanks)..where((t) => t.diveId.equals('dive-1'))).get();

  test('removing a cylinder from a dive with a source records it', () async {
    final dive = await createDive();
    await addSource();

    await repository.updateDive(dive.copyWith(tanks: [dive.tanks.first]));

    final record = await RemovedCylinders.read(db, 'dive-1');
    expect(record.removed, hasLength(1));
    expect(record.removed.single.tankOrder, 1);
    expect(record.removed.single.startPressure, 150.0);
  });

  test('a dive with no source records nothing', () async {
    final dive = await createDive();

    await repository.updateDive(dive.copyWith(tanks: [dive.tanks.first]));

    final row = await (db.select(
      db.dives,
    )..where((t) => t.id.equals('dive-1'))).getSingle();
    expect(row.removedCylinders, isNull);
  });

  test('replacing the cylinders in bulk records each one replaced', () async {
    await createDive();
    await addSource();

    await repository.bulkReplaceTanks(
      ['dive-1'],
      const [domain.DiveTank(id: '', volume: 12)],
    );
    await repository.bulkReplaceTanks(
      ['dive-1'],
      const [domain.DiveTank(id: '', volume: 12)],
    );

    final record = await RemovedCylinders.read(db, 'dive-1');
    expect(record.removed.map((c) => c.startPressure), [200.0, 150.0, null]);
  });

  test('a resync after the removal does not add the cylinder back', () async {
    final dive = await createDive();
    await addSource();
    final service = DiveReimportService(db: db);
    final fileData = {
      'tanks': [
        {'order': 0, 'startPressure': 200.0},
        {'order': 1, 'startPressure': 150.0},
      ],
    };
    // A first resync accounts for the dive's cylinders.
    await service.applyReimport(
      diveId: 'dive-1',
      diveData: fileData,
      now: DateTime(2026, 12, 8),
    );

    await repository.updateDive(dive.copyWith(tanks: [dive.tanks.first]));
    await service.applyReimport(
      diveId: 'dive-1',
      diveData: fileData,
      now: DateTime(2026, 12, 9),
    );

    expect((await rows()).map((t) => t.id), ['t-back']);
  });

  test('a downloaded dive starts accounted for against its computer', () async {
    await db
        .into(db.diveComputers)
        .insert(
          const DiveComputersCompanion(
            id: Value('computer-1'),
            name: Value('Perdix 2'),
            createdAt: Value(0),
            updatedAt: Value(0),
          ),
        );
    final points = const DiveParser().parseProfile(
      DownloadedDive(
        startTime: DateTime.utc(2026, 12, 8, 9),
        durationSeconds: 60,
        maxDepth: 4.0,
        profile: const [
          ProfileSample(timeSeconds: 0, depth: 3.0),
          ProfileSample(timeSeconds: 60, depth: 4.0),
        ],
      ),
    );

    final diveId = await DiveComputerRepository().importProfile(
      computerId: 'computer-1',
      profileStartTime: DateTime(2026, 12, 8, 9),
      points: points,
      durationSeconds: 60,
    );

    final source = await (db.select(
      db.diveDataSources,
    )..where((t) => t.diveId.equals(diveId))).getSingle();
    expect(
      (await RemovedCylinders.read(db, diveId)).isReconciled(source.id),
      isTrue,
    );
  });
}
