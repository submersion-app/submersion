import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_batch_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// The first re-parse of a log kept from a logbook file (issue #4165) meets
/// the cylinders the file listed, which no computer has read yet. It reads
/// onto them, as an import that decodes the log at once does.
void main() {
  late AppDatabase db;
  late ReparseBatchService batch;
  final now = DateTime.utc(2026, 1, 15, 10);

  setUp(() async {
    db = createTestDatabase();
    batch = ReparseBatchService(ReparseService(db: db));
    await insertDiver(db, 'diver-1');
    await insertDive(db, 'd1', diverId: 'diver-1');
  });

  tearDown(() => db.close());

  Future<void> addSource({String fileFormat = 'shearwaterDb'}) => db
      .into(db.diveDataSources)
      .insert(
        DiveDataSourcesCompanion(
          id: const Value('s1'),
          diveId: const Value('d1'),
          isPrimary: const Value(true),
          sourceFileFormat: Value(fileFormat),
          rawData: Value(Uint8List.fromList([1, 2, 3])),
          descriptorVendor: const Value('Shearwater'),
          descriptorProduct: const Value('Teric'),
          descriptorModel: const Value(8),
          maxDepth: const Value(30),
          duration: const Value(2400),
          importedAt: Value(now),
          createdAt: Value(now),
        ),
      );

  Future<void> addTank(
    String id, {
    required int order,
    required double o2,
    double? start,
    double? end,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion(
          id: Value(id),
          diveId: const Value('d1'),
          tankOrder: Value(order),
          o2Percent: Value(o2),
          startPressure: Value(start),
          endPressure: Value(end),
        ),
      );

  // As the importer leaves the dive (issue #5520).
  Future<void> writeRecord([List<RemovedCylinder> removed = const []]) =>
      (db.update(db.dives)..where((t) => t.id.equals('d1'))).write(
        DivesCompanion(
          removedCylinders: Value(
            RemovedCylinders(reconciled: {'s1'}, removed: removed).encode(),
          ),
        ),
      );

  Future<List<DiveTank>> tanks() => (db.select(
    db.diveTanks,
  )..orderBy([(t) => OrderingTerm(expression: t.tankOrder)])).get();

  /// A dive on [mixes], breathing the one at [breathed] in each third.
  pigeon.ParsedDive parsed(
    List<double> mixes, {
    List<int> breathed = const [0],
    List<(double, double)> pressures = const [],
  }) => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 2026,
    dateTimeMonth: 1,
    dateTimeDay: 15,
    dateTimeHour: 10,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: 30,
    avgDepthMeters: 15,
    durationSeconds: 2400,
    samples: [
      pigeon.ProfileSample(
        timeSeconds: 0,
        depthMeters: 0,
        gasMixIndex: breathed.first,
      ),
      pigeon.ProfileSample(
        timeSeconds: 1200,
        depthMeters: 30,
        gasMixIndex: breathed.first,
      ),
      for (final (i, gas) in breathed.skip(1).indexed)
        pigeon.ProfileSample(
          timeSeconds: 1800 + 60 * i,
          depthMeters: 12,
          gasMixIndex: gas,
        ),
      pigeon.ProfileSample(
        timeSeconds: 2400,
        depthMeters: 0,
        gasMixIndex: breathed.last,
      ),
    ],
    tanks: [
      for (final (i, (start, end)) in pressures.indexed)
        pigeon.TankInfo(
          index: i,
          gasMixIndex: i,
          startPressureBar: start,
          endPressureBar: end,
        ),
    ],
    gasMixes: [
      for (final (i, o2) in mixes.indexed)
        pigeon.GasMix(index: i, o2Percent: o2, hePercent: 0),
    ],
    events: const [],
  );

  Future<void> reparse(pigeon.ParsedDive dive) async {
    final result = await batch.run([
      'd1',
    ], parseFn: (vendor, product, model, raw) async => dive);
    expect(result.failures, isEmpty);
    expect(result.succeeded, 1);
  }

  Future<List<String>> switchedTo() async => [
    for (final s in await db.select(db.gasSwitches).get()) s.tankId,
  ];

  for (final format in ['shearwaterDb', 'macdiveSqlite']) {
    test("a $format dive's cylinders are read onto, not doubled", () async {
      await addSource(fileFormat: format);
      await addTank('back', order: 0, o2: 32, start: 200, end: 50);
      await addTank('stage', order: 1, o2: 50, start: 190, end: 120);
      await writeRecord();

      await reparse(parsed([32, 50], breathed: [0, 1]));

      final stored = await tanks();
      expect(stored.map((t) => t.id), ['back', 'stage']);
      expect(stored.map((t) => t.sourceTankIndex), [0, 1]);
      expect(stored.map((t) => t.startPressure), [200, 190]);
      expect(await switchedTo(), ['stage']);
    });
  }

  test('a cylinder is found by its gas when the lists differ', () async {
    await addSource();
    await addTank('stage', order: 0, o2: 50);
    await addTank('back', order: 1, o2: 32);
    await writeRecord();

    await reparse(parsed([32, 50], breathed: [0, 1]));

    final stored = await tanks();
    expect(stored.map((t) => (t.id, t.sourceTankIndex)), [
      ('stage', 1),
      ('back', 0),
    ]);
    expect(stored.map((t) => t.o2Percent), [50, 32]);
  });

  test('a start pressure tells the cylinders apart before the gas', () async {
    // The export can give every cylinder the first gas.
    await addSource();
    await addTank('stage', order: 0, o2: 32, start: 190, end: 120);
    await addTank('back', order: 1, o2: 32, start: 200, end: 50);
    await writeRecord();

    await reparse(
      parsed(
        [32, 50],
        breathed: [0, 1],
        pressures: [(200.4, 50.2), (190.3, 120.1)],
      ),
    );

    final stored = await tanks();
    expect(stored.map((t) => (t.id, t.sourceTankIndex)), [
      ('stage', 1),
      ('back', 0),
    ]);
    expect(stored.map((t) => t.o2Percent), [50, 32]);
  });

  test('a single cylinder takes the one gas the dive was on', () async {
    await addSource();
    await addTank('back', order: 0, o2: 21, start: 200, end: 50);
    await writeRecord();

    await reparse(parsed([32]));

    final stored = (await tanks()).single;
    expect((stored.id, stored.o2Percent), ('back', 32));
  });

  test('a gas set on the computer but not used adds no cylinder', () async {
    await addSource();
    await addTank('back', order: 0, o2: 32, start: 200, end: 50);
    await writeRecord();

    await reparse(parsed([32, 50, 99]));
    expect((await tanks()).map((t) => t.id), ['back']);

    // Nor does a later re-parse of the same log.
    await reparse(parsed([32, 50, 99]));
    expect((await tanks()).map((t) => t.id), ['back']);
  });

  test('a gas the diver breathed that the file lacks is added', () async {
    await addSource();
    await addTank('back', order: 0, o2: 32, start: 200, end: 50);
    await writeRecord();

    await reparse(parsed([32, 50], breathed: [0, 1]));

    final stored = await tanks();
    expect(stored.map((t) => t.o2Percent), [32, 50]);
    expect(await switchedTo(), [stored.last.id]);
  });

  test('a cylinder of the file the computer never read stays', () async {
    await addSource();
    await addTank('left', order: 0, o2: 32, start: 200, end: 60);
    await addTank('right', order: 1, o2: 32, start: 200, end: 70);
    await writeRecord();

    await reparse(parsed([32]));

    final stored = await tanks();
    expect(stored.map((t) => (t.id, t.sourceTankIndex)), [
      ('left', 0),
      ('right', null),
    ]);
    expect(stored.map((t) => t.endPressure), [60, 70]);
  });

  test('a cylinder the diver removed since does not come back', () async {
    await addSource();
    await addTank('stage', order: 1, o2: 50);
    await writeRecord([const RemovedCylinder(tankOrder: 0, o2Percent: 32)]);

    await reparse(parsed([50, 32], breathed: [1, 0]));
    await reparse(parsed([50, 32], breathed: [1, 0]));

    final stored = (await tanks()).single;
    expect((stored.id, stored.sourceTankIndex), ('stage', 0));
  });

  test('a file that lists no cylinder takes them all', () async {
    await addSource();
    await writeRecord();

    await reparse(parsed([32, 50], breathed: [0, 1]));

    expect((await tanks()).map((t) => t.o2Percent), [32, 50]);
  });

  test("a download's cylinder without an index stays the diver's", () async {
    await addSource(fileFormat: 'uddf');
    await addTank('own', order: 0, o2: 32);
    await writeRecord();

    await reparse(parsed([32]));

    expect(await tanks(), hasLength(2));
  });
}
