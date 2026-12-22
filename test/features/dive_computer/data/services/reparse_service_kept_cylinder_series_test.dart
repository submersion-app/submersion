import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/tank_pressure_series_codec.dart';

/// Issue #5524: a re-parse keeps a cylinder it cannot pair (a hand-set
/// mark, a gas switch the diver kept naming it, or a cylinder the diver
/// added), so it keeps that cylinder's
/// pressure series too. Only the series of the cylinders the parse pairs,
/// and of those it removes, are replaced, as resync does (#276).
void main() {
  late AppDatabase db;
  late TankPressureSeriesRepository tankSeries;
  final nowMs = DateTime.utc(2026, 12, 8, 9).millisecondsSinceEpoch;
  const unknownGasMixIndex = 4294967295;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    tankSeries = TankPressureSeriesRepository(
      database: db,
      syncRepository: SyncRepository(database: db),
    );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(nowMs),
            diveMode: const Value('oc'),
            notes: const Value(''),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value('comp-1'),
            name: const Value('Perdix 2'),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-1'),
            diveId: const Value('dive-1'),
            computerId: const Value('comp-1'),
            isPrimary: const Value(true),
            sourceFormat: const Value('dive_computer'),
            descriptorVendor: const Value('Shearwater'),
            descriptorProduct: const Value('Perdix 2'),
            descriptorModel: const Value(0),
            rawData: Value(Uint8List.fromList(List.filled(64, 0xAB))),
            importedAt: Value(now),
            createdAt: Value(now),
          ),
        );
  });

  tearDown(() => db.close());

  /// A parse that reports only cylinder 0, with its transmitter's pressure
  /// in the samples when [sampled].
  pigeon.ParsedDive parse({bool sampled = true}) => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 2026,
    dateTimeMonth: 12,
    dateTimeDay: 8,
    dateTimeHour: 9,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: 20.0,
    avgDepthMeters: 12.0,
    durationSeconds: 1800,
    diveMode: 'oc',
    samples: [
      for (var m = 0; m < 30; m++)
        pigeon.ProfileSample(
          timeSeconds: m * 60,
          depthMeters: m == 0 ? 0.0 : 20.0,
          pressureBar: sampled ? 200.0 - m * 3.0 : null,
          tankIndex: sampled ? 0 : null,
          tankPressuresBar: sampled ? [200.0 - m * 3.0] : null,
          gasMixIndex: 0,
        ),
    ],
    tanks: [
      pigeon.TankInfo(
        index: 0,
        gasMixIndex: unknownGasMixIndex,
        startPressureBar: 200.0,
        endPressureBar: 113.0,
      ),
    ],
    gasMixes: [pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0)],
    events: const [],
  );

  Future<void> storeTank(
    String id, {
    required int order,
    int? sourceIndex,
    String? marks,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion(
          id: Value(id),
          diveId: const Value('dive-1'),
          computerId: const Value('comp-1'),
          o2Percent: const Value(21.0),
          hePercent: const Value(0.0),
          startPressure: const Value(200.0),
          tankOrder: Value(order),
          sourceTankIndex: Value(sourceIndex),
          tankRole: const Value('backGas'),
          handSetFields: Value(marks),
        ),
      );

  Future<String> storeSeries(String tankId, double start) =>
      tankSeries.insertSeries(
        diveId: 'dive-1',
        tankId: tankId,
        computerId: 'comp-1',
        sourceId: 'src-1',
        samples: [
          TankPressureSample(timestamp: 0, pressure: start),
          TankPressureSample(timestamp: 600, pressure: start - 50),
        ],
      );

  /// The dive as stored before the re-parse: cylinder 0, which the parse
  /// pairs; cylinder 1 with a value the diver set by hand; a cylinder the
  /// diver added, with no source index; and cylinder 3, which the parse no
  /// longer reports and which goes. Each carries this source's pressure.
  Future<Map<String, String>> storeDive() async {
    await storeTank('tank-0', order: 0, sourceIndex: 0);
    await storeTank(
      'tank-1',
      order: 1,
      sourceIndex: 1,
      marks: '["startPressure"]',
    );
    await storeTank('tank-added', order: 2);
    await storeTank('tank-3', order: 3, sourceIndex: 3);
    return {
      'tank-0': await storeSeries('tank-0', 200),
      'tank-1': await storeSeries('tank-1', 190),
      'tank-added': await storeSeries('tank-added', 180),
      'tank-3': await storeSeries('tank-3', 170),
    };
  }

  Future<void> reparse(pigeon.ParsedDive parsed) =>
      ReparseService(db: db).applyParsedUpdate(
        diveId: 'dive-1',
        sourceRowId: 'src-1',
        parsed: parsed,
        descriptorVendor: 'Shearwater',
        descriptorProduct: 'Perdix 2',
        descriptorModel: 0,
        libdivecomputerVersion: '0.9.0',
      );

  Future<Map<String, String>> seriesTankById() async => {
    for (final row in await db.select(db.tankPressureSeries).get())
      row.id: row.tankId,
  };

  Future<Set<String>> seriesTombstones() async => {
    for (final row in await db.select(db.deletionLog).get())
      if (row.entityType == TankPressureSeriesRepository.entityType)
        row.recordId,
  };

  Future<Set<String>> tankIds() async => {
    for (final row in await db.select(db.diveTanks).get()) row.id,
  };

  test('keeps the series of the cylinders it keeps but cannot pair', () async {
    final before = await storeDive();

    await reparse(parse());

    expect(await tankIds(), {
      'tank-0',
      'tank-1',
      'tank-added',
    }, reason: 'the marked and the added cylinder stay; cylinder 3 goes');
    final after = await seriesTankById();
    expect(after[before['tank-1']], 'tank-1', reason: 'marked: kept');
    expect(after[before['tank-added']], 'tank-added', reason: 'added: kept');
    final tombstones = await seriesTombstones();
    expect(tombstones, isNot(contains(before['tank-1'])));
    expect(tombstones, isNot(contains(before['tank-added'])));
  });

  test('replaces the series of the cylinder it pairs', () async {
    final before = await storeDive();

    await reparse(parse());

    final after = await seriesTankById();
    expect(after.containsKey(before['tank-0']), isFalse);
    expect(
      after.values.where((tankId) => tankId == 'tank-0'),
      hasLength(1),
      reason: 'the parse writes the transmitter series afresh',
    );
    expect(await seriesTombstones(), contains(before['tank-0']));
  });

  test('tombstones the series of a cylinder it removes', () async {
    final before = await storeDive();

    await reparse(parse());

    expect(await seriesTombstones(), contains(before['tank-3']));
  });

  test(
    'keeps the series of a cylinder a gas switch the diver kept names',
    () async {
      // A switch list the diver edited stays through a re-parse (issue #32),
      // and so does the cylinder a switch in it names, unpaired.
      await (db.update(db.dives)..where((t) => t.id.equals('dive-1'))).write(
        const DivesCompanion(gasSwitchesEdited: Value(true)),
      );
      await storeTank('tank-0', order: 0, sourceIndex: 0);
      await storeTank('tank-switched', order: 1, sourceIndex: 1);
      await db
          .into(db.gasSwitches)
          .insert(
            GasSwitchesCompanion(
              id: const Value('switch-1'),
              diveId: const Value('dive-1'),
              timestamp: const Value(900),
              tankId: const Value('tank-switched'),
              createdAt: Value(nowMs),
            ),
          );
      final switched = await storeSeries('tank-switched', 190);

      await reparse(parse());

      expect(await tankIds(), contains('tank-switched'));
      expect((await seriesTankById())[switched], 'tank-switched');
      expect(await seriesTombstones(), isNot(contains(switched)));
    },
  );

  test('removes a paired cylinder series the parse no longer samples, so a '
      'parser fix can drop a false record', () async {
    final before = await storeDive();

    await reparse(parse(sampled: false));

    final after = await seriesTankById();
    expect(after.values, isNot(contains('tank-0')));
    expect(await seriesTombstones(), contains(before['tank-0']));
    expect(after[before['tank-1']], 'tank-1');
    expect(after[before['tank-added']], 'tank-added');
  });
}
