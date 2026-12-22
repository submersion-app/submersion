import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart'
    hide Dive, DiveTank, Diver;
import 'package:submersion/core/database/database.dart' as rows show DiveTank;
import 'package:submersion/features/dive_computer/data/services/planned_dive_fill_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';

import '../../../../helpers/test_database.dart';

/// A planned dive filled from a download (issue #2002) keeps, on each
/// cylinder, the computer index it took, so the download's pressure series
/// and every later re-parse reach the cylinder the computer read, not the
/// one that happens to sit at that position in the plan.
void main() {
  late AppDatabase db;
  late DiveRepository dives;
  late String diverId;
  const computerId = 'computer-1';

  setUp(() async {
    db = await setUpTestDatabase();
    dives = DiveRepository();
    diverId = (await DiverRepository().createDiver(
      Diver(
        id: '',
        name: 'Planner',
        isDefault: true,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    )).id;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value(computerId),
            name: const Value('Perdix'),
            manufacturer: const Value('Shearwater'),
            model: const Value('Perdix'),
            serialNumber: const Value('SN-1'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  // The computer's cylinder 0 is air it never used; cylinder 1 is the
  // EAN32 the plan named, read by a transmitter.
  DownloadedDive download() => DownloadedDive(
    startTime: DateTime(2026, 6, 1, 9, 3),
    durationSeconds: 2700,
    maxDepth: 18.4,
    avgDepth: 11.2,
    profile: [
      for (var t = 0; t <= 2700; t += 30)
        ProfileSample(
          timeSeconds: t,
          depth: t < 2400 ? 15 : 3,
          pressure: 200 - t / 20,
          tankIndex: 1,
        ),
    ],
    tanks: const [
      DownloadedTank(index: 0, o2Percent: 21),
      DownloadedTank(
        index: 1,
        o2Percent: 32,
        startPressure: 200,
        endPressure: 65,
        transmitterSerial: '123456',
      ),
    ],
    events: const [],
    rawFingerprint: Uint8List.fromList([7, 7]),
  );

  Future<Dive> plannedDive() => dives.createPlannedDive(
    Dive(
      id: '',
      diverId: diverId,
      dateTime: DateTime(2026, 6, 1, 9),
      tanks: const [DiveTank(id: '', gasMix: GasMix(o2: 32), volume: 12)],
    ),
  );

  Future<List<rows.DiveTank>> storedTanks(String diveId) =>
      (db.select(db.diveTanks)
            ..where((t) => t.diveId.equals(diveId))
            ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]))
          .get();

  test('each cylinder keeps the computer index and computer it took', () async {
    final planned = await plannedDive();

    await PlannedDiveFillService().fill(
      targetDiveId: planned.id,
      dive: download(),
      computerId: computerId,
    );

    final tanks = await storedTanks(planned.id);
    expect(
      [for (final t in tanks) (t.o2Percent, t.sourceTankIndex, t.computerId)],
      [(32.0, 1, computerId), (21.0, 0, computerId)],
    );
  });

  test('the transmitter series lands on the planned EAN32, not the air '
      'appended after it', () async {
    final planned = await plannedDive();

    await PlannedDiveFillService().fill(
      targetDiveId: planned.id,
      dive: download(),
      computerId: computerId,
    );

    final tanks = await storedTanks(planned.id);
    final series = await (db.select(
      db.tankPressureSeries,
    )..where((t) => t.diveId.equals(planned.id))).get();
    expect(series, hasLength(1));
    expect(
      series.single.tankId,
      tanks.singleWhere((t) => t.o2Percent == 32).id,
    );
  });

  test('the fill records the source as accounted for, as a download of a '
      'new dive does (issue #5520)', () async {
    final planned = await plannedDive();

    await PlannedDiveFillService().fill(
      targetDiveId: planned.id,
      dive: download(),
      computerId: computerId,
    );

    final source = await (db.select(
      db.diveDataSources,
    )..where((t) => t.diveId.equals(planned.id))).getSingle();
    final record = await RemovedCylinders.read(db, planned.id);
    expect(record.isReconciled(source.id), isTrue);
  });
}
