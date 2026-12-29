import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/export/models/uddf_import_result.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/universal_import/data/services/shearwater_transmitter_serials.dart'
    show readingsMovedOffKey;

import '../../../../core/services/export/uddf/uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;
import '../../../../helpers/fake_hosts.dart';
import '../../../../helpers/test_database.dart';

/// A resync that places a reading on another cylinder than the import did
/// (issue #5931: Shearwater Cloud readings now follow the transmitter that
/// logged them) takes the old copy off the cylinder it moved from, so that
/// cylinder no longer shows a pressure curve that is not its own.
void main() {
  late AppDatabase db;

  setUp(() async {
    serveFakeHost('api.open-meteo.com');
    serveFakeHost('nominatim.openstreetmap.org');
    db = await setUpTestDatabase();
  });

  tearDown(() async => tearDownTestDatabase());

  /// A dive with a switched-on transmitter that never read (T1) and the one
  /// that did (T2), every reading on the cylinder at [readingsOn] (none for
  /// null). [movedOffT1] is the mark the Shearwater mapper sets on T1 once it
  /// puts the readings it used to leave there on T2.
  Map<String, dynamic> dive({
    required int? readingsOn,
    bool movedOffT1 = false,
  }) => {
    'dateTime': DateTime.utc(2025, 3, 10, 9),
    'maxDepth': 30.0,
    'runtime': const Duration(minutes: 40),
    'tanks': [
      {
        'name': 'T1',
        'gasMix': const GasMix(o2: 32.0),
        if (movedOffT1) readingsMovedOffKey: true,
      },
      {
        'name': 'T2',
        'gasMix': const GasMix(o2: 32.0),
        'startPressure': 200.0,
        'endPressure': 100.0,
      },
    ],
    'profile': [
      for (final (t, depth, bar) in [
        (0, 0.0, 200.0),
        (600, 30.0, 150.0),
        (2400, 0.0, 100.0),
      ])
        {
          'timestamp': t,
          'depth': depth,
          'allTankPressures': [
            if (readingsOn != null) {'tankIndex': readingsOn, 'pressure': bar},
            // T2 reads on, so the resync rebuilds pressures at all.
            if (readingsOn == null) {'tankIndex': 1, 'pressure': bar - 10},
          ],
        },
    ],
  };

  /// Imports the dive as a build before the fix did: T2's readings on T1.
  Future<(String, List<DiveTank>)> importTheOldWay() async {
    final data = UddfImportResult(dives: [dive(readingsOn: 0)]);
    await UddfEntityImporter().import(
      data: data,
      selections: UddfImportSelections.selectAll(data),
      repositories: buildRepositories(),
      diverId: await createTestDiver(),
    );
    final diveId = (await DiveRepository().getAllDives()).single.id;
    final tanks =
        await (db.select(db.diveTanks)
              ..where((t) => t.diveId.equals(diveId))
              ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]))
            .get();
    return (diveId, tanks);
  }

  Future<List<TankPressureSeriesRow>> seriesOn(String tankId) => (db.select(
    db.tankPressureSeries,
  )..where((t) => t.tankId.equals(tankId))).get();

  test('the readings leave the cylinder they moved from', () async {
    final (diveId, tanks) = await importTheOldWay();
    final [t1, t2] = tanks;
    final imported = await seriesOn(t1.id);
    expect(imported, hasLength(1));
    expect(imported.single.sourceId, isNotNull);

    await DiveReimportService(db: db).applyReimport(
      diveId: diveId,
      diveData: dive(readingsOn: 1, movedOffT1: true),
      now: DateTime.utc(2026),
    );

    expect(await seriesOn(t1.id), isEmpty);
    final moved = await seriesOn(t2.id);
    expect(moved, hasLength(1));
    expect(moved.single.sourceId, imported.single.sourceId);
  });

  test('a series another source recorded on that cylinder stays', () async {
    final (diveId, tanks) = await importTheOldWay();
    final [t1, _] = tanks;
    // Readings the diver entered by hand belong to no source.
    await TankPressureRepository(database: db).insertTankSeries(diveId, [
      (
        tankId: t1.id,
        sourceId: null,
        computerId: null,
        samples: const [(timestamp: 0, pressure: 210.0)],
      ),
    ]);

    await DiveReimportService(db: db).applyReimport(
      diveId: diveId,
      diveData: dive(readingsOn: 1, movedOffT1: true),
      now: DateTime.utc(2026),
    );

    final kept = await seriesOn(t1.id);
    expect(kept.map((s) => s.sourceId), [null]);
  });

  test(
    'readings the parser dropped as uncertain stay where they were',
    () async {
      // The file gives T1 no readings, but nothing says they moved: the
      // parser could not tell which cylinder reported them.
      final (diveId, tanks) = await importTheOldWay();
      final [t1, _] = tanks;
      final imported = await seriesOn(t1.id);

      await DiveReimportService(db: db).applyReimport(
        diveId: diveId,
        diveData: dive(readingsOn: null),
        now: DateTime.utc(2026),
      );

      expect((await seriesOn(t1.id)).map((s) => s.id), [imported.single.id]);
    },
  );
}
