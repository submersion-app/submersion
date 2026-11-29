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

/// Issue #5151: a UDDF import before #4363 stored every cylinder at order 0
/// with no source index. Once the dive was merged with a download from a
/// computer with a transmitter, a re-parse paired the transmitter with
/// whichever cylinder sorted first, overwriting a deco cylinder with the
/// back gas's mix, size and pressures, and dropping the real back-gas
/// cylinder's series. The re-parse must find the transmitter's cylinder by
/// the series it already carries or by its start pressure, as the download
/// does since #4388, and leave the other cylinders alone.
void main() {
  late AppDatabase db;
  final nowMs = DateTime.utc(2026, 11, 20, 9).millisecondsSinceEpoch;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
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
            importedAt: Value(now),
            createdAt: Value(now),
          ),
        );
  });

  tearDown(() => db.close());

  /// 40 minutes on air from the transmitter, 210 down to 90 bar. With
  /// [withDeco], the last minutes are on EAN50 and then O2, two gases the
  /// computer knows only by mix, with no transmitter or pressure.
  pigeon.ParsedDive parse({bool withDeco = false}) {
    int gasAt(int m) => !withDeco || m < 34
        ? 0
        : m < 38
        ? 1
        : 2;
    pigeon.ProfileSample minute(int m) => pigeon.ProfileSample(
      timeSeconds: m * 60,
      depthMeters: 30.0,
      pressureBar: 210.0 - m * 3.0,
      tankIndex: 0,
      tankPressuresBar: [210.0 - m * 3.0],
      gasMixIndex: gasAt(m),
    );
    return pigeon.ParsedDive(
      fingerprint: 'fp',
      dateTimeYear: 2026,
      dateTimeMonth: 11,
      dateTimeDay: 20,
      dateTimeHour: 9,
      dateTimeMinute: 0,
      dateTimeSecond: 0,
      maxDepthMeters: 30.0,
      avgDepthMeters: 20.0,
      durationSeconds: 2460,
      diveMode: 'oc',
      samples: [for (var m = 0; m <= 40; m++) minute(m)],
      tanks: [
        pigeon.TankInfo(
          index: 0,
          gasMixIndex: 0,
          volumeLiters: 17.0,
          startPressureBar: 210.0,
          endPressureBar: 90.0,
          transmitterSerial: 109623,
        ),
      ],
      gasMixes: [
        pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0),
        if (withDeco) ...[
          pigeon.GasMix(index: 1, o2Percent: 50.0, hePercent: 0.0),
          pigeon.GasMix(index: 2, o2Percent: 100.0, hePercent: 0.0),
        ],
      ],
      events: const [],
    );
  }

  /// The cylinders the old UDDF import wrote, every one at order 0 and with
  /// no source index; the deco cylinders sort first. [computerId] is the
  /// computer a later relink stamped on them, or null for a file's own rows.
  /// [withPressures] stores each cylinder's start pressure from the file.
  Future<void> storeOldImport({
    String? computerId = 'comp-1',
    bool withPressures = true,
  }) async {
    Future<void> store(
      String id, {
      required double o2,
      required double volume,
      required double start,
      required double end,
      required String role,
    }) => db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion(
            id: Value(id),
            diveId: const Value('dive-1'),
            computerId: Value(computerId),
            volume: Value(volume),
            o2Percent: Value(o2),
            hePercent: const Value(0.0),
            startPressure: Value(withPressures ? start : null),
            endPressure: Value(withPressures ? end : null),
            tankOrder: const Value(0),
            tankRole: Value(role),
          ),
        );
    await store(
      'deco-al80',
      o2: 50.0,
      volume: 11.1,
      start: 200.0,
      end: 150.0,
      role: 'deco',
    );
    await store(
      'deco-o2',
      o2: 100.0,
      volume: 7.0,
      start: 190.0,
      end: 160.0,
      role: 'deco',
    );
    await store(
      'back-twin',
      o2: 21.0,
      volume: 24.0,
      start: 210.0,
      end: 90.0,
      role: 'backGas',
    );
  }

  Future<void> storeSeries(String tankId, {double start = 210.0}) =>
      TankPressureSeriesRepository(
        database: db,
        syncRepository: SyncRepository(database: db),
      ).insertSeries(
        diveId: 'dive-1',
        tankId: tankId,
        computerId: 'comp-1',
        sourceId: 'src-1',
        samples: [
          for (var m = 0; m <= 40; m++)
            TankPressureSample(timestamp: m * 60, pressure: start - m * 3.0),
        ],
      );

  /// A computer with no transmitter, breathing [o2] the whole dive.
  pigeon.ParsedDive parseGasOnly(double o2) => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 2026,
    dateTimeMonth: 11,
    dateTimeDay: 20,
    dateTimeHour: 9,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: 6.0,
    avgDepthMeters: 6.0,
    durationSeconds: 600,
    diveMode: 'oc',
    samples: [
      for (var m = 0; m <= 10; m++)
        pigeon.ProfileSample(
          timeSeconds: m * 60,
          depthMeters: 6.0,
          gasMixIndex: 0,
        ),
    ],
    tanks: const [],
    gasMixes: [pigeon.GasMix(index: 0, o2Percent: o2, hePercent: 0.0)],
    events: const [],
  );

  Future<void> reparse([pigeon.ParsedDive? parsed]) =>
      ReparseService(db: db).applyParsedUpdate(
        diveId: 'dive-1',
        sourceRowId: 'src-1',
        parsed: parsed ?? parse(),
        descriptorVendor: 'Shearwater',
        descriptorProduct: 'Perdix 2',
        descriptorModel: 0,
        libdivecomputerVersion: null,
      );

  Future<DiveTank> row(String id) =>
      (db.select(db.diveTanks)..where((t) => t.id.equals(id))).getSingle();

  Future<Set<String>> seriesTankIds() async => {
    for (final s in await db.select(db.tankPressureSeries).get()) s.tankId,
  };

  void expectUntouchedDeco(DiveTank deco, {required double o2}) {
    expect(deco.o2Percent, o2);
    expect(deco.transmitterSerial, isNull);
    expect(deco.sourceTankIndex, isNull);
  }

  test('the transmitter lands on the cylinder whose start pressure matches, '
      'on rows a relink stamped with the computer', () async {
    await storeOldImport();

    await reparse();

    final back = await row('back-twin');
    expect(back.transmitterSerial, '109623');
    expect(back.sourceTankIndex, 0);
    expect(back.startPressure, 210.0);
    final al80 = await row('deco-al80');
    expectUntouchedDeco(al80, o2: 50.0);
    expect(al80.volume, 11.1);
    expect(al80.startPressure, 200.0);
    expectUntouchedDeco(await row('deco-o2'), o2: 100.0);
    expect(await seriesTankIds(), {'back-twin'});
    expect(await db.select(db.diveTanks).get(), hasLength(3));
  });

  test(
    'the same holds for a file import\'s own rows with no computer',
    () async {
      await storeOldImport(computerId: null);

      await reparse();

      expect((await row('back-twin')).transmitterSerial, '109623');
      expectUntouchedDeco(await row('deco-al80'), o2: 50.0);
      expect(await seriesTankIds(), {'back-twin'});
    },
  );

  test('with no start pressures stored, the cylinder that carries this '
      'source\'s pressure series takes the transmitter', () async {
    await storeOldImport(withPressures: false);
    await storeSeries('back-twin');

    await reparse();

    final back = await row('back-twin');
    expect(back.transmitterSerial, '109623');
    expect(back.sourceTankIndex, 0);
    final al80 = await row('deco-al80');
    expectUntouchedDeco(al80, o2: 50.0);
    expect(al80.volume, 11.1);
    expect(al80.startPressure, isNull);
    expectUntouchedDeco(await row('deco-o2'), o2: 100.0);
    expect(await seriesTankIds(), {'back-twin'});
    expect(await db.select(db.diveTanks).get(), hasLength(3));
  });

  test('with nothing to tell the cylinders apart, the transmitter gets a '
      'cylinder of its own and every stored one stays as it was', () async {
    await storeOldImport(withPressures: false);

    await reparse();

    final al80 = await row('deco-al80');
    expectUntouchedDeco(al80, o2: 50.0);
    expect(al80.volume, 11.1);
    expectUntouchedDeco(await row('deco-o2'), o2: 100.0);
    final back = await row('back-twin');
    expect(back.transmitterSerial, isNull);
    final added = (await db.select(db.diveTanks).get()).where(
      (t) => !{'deco-al80', 'deco-o2', 'back-twin'}.contains(t.id),
    );
    expect(added, hasLength(1));
    expect(added.single.transmitterSerial, '109623');
    expect(added.single.sourceTankIndex, 0);
  });

  test('a lone cylinder at order 0 is still paired by its order', () async {
    await db
        .into(db.diveTanks)
        .insert(
          const DiveTanksCompanion(
            id: Value('only'),
            diveId: Value('dive-1'),
            computerId: Value('comp-1'),
            o2Percent: Value(32.0),
            hePercent: Value(0.0),
            tankOrder: Value(0),
          ),
        );

    await reparse();

    final only = await row('only');
    expect(only.transmitterSerial, '109623');
    expect(only.o2Percent, 21.0);
    expect(await db.select(db.diveTanks).get(), hasLength(1));
  });

  test('a cylinder with no pressure on the parse keeps an ambiguous row of '
      'its own mix', () async {
    await storeOldImport(withPressures: false);

    await reparse(parseGasOnly(50.0));

    final al80 = await row('deco-al80');
    expect(al80.sourceTankIndex, 0);
    expect(al80.o2Percent, 50.0);
    expect(await db.select(db.diveTanks).get(), hasLength(3));
  });

  test('a cylinder with no pressure on the parse leaves an ambiguous row of '
      'another mix alone', () async {
    await storeOldImport(withPressures: false);

    await reparse(parseGasOnly(32.0));

    expectUntouchedDeco(await row('deco-al80'), o2: 50.0);
    expect(await db.select(db.diveTanks).get(), hasLength(4));
  });

  Future<void> setStart(String id, double bar) =>
      (db.update(db.diveTanks)..where((t) => t.id.equals(id))).write(
        DiveTanksCompanion(startPressure: Value(bar)),
      );

  test('the series outranks a start pressure that only happens to agree '
      'on another cylinder', () async {
    await storeOldImport();
    await setStart('deco-al80', 210.0);
    await setStart('back-twin', 208.0);
    await storeSeries('back-twin');

    await reparse();

    expect((await row('back-twin')).transmitterSerial, '109623');
    final al80 = await row('deco-al80');
    expectUntouchedDeco(al80, o2: 50.0);
    expect(al80.volume, 11.1);
    expect(await seriesTankIds(), {'back-twin'});
    expect(await db.select(db.diveTanks).get(), hasLength(3));
  });

  test('the series wins even when its stored start pressure differs from '
      'the header by more than the tolerance', () async {
    await storeOldImport();
    await setStart('back-twin', 205.0);
    await storeSeries('back-twin');

    await reparse();

    expect((await row('back-twin')).transmitterSerial, '109623');
    expectUntouchedDeco(await row('deco-al80'), o2: 50.0);
    expect(await db.select(db.diveTanks).get(), hasLength(3));
  });

  test('unmeasured deco gases pair with the stored cylinders of their mix '
      'instead of growing duplicates', () async {
    await storeOldImport();

    await reparse(parse(withDeco: true));

    final tanks = await db.select(db.diveTanks).get();
    expect(tanks, hasLength(3), reason: 'no duplicate deco cylinders');
    expect((await row('back-twin')).transmitterSerial, '109623');
    final al80 = await row('deco-al80');
    expect(al80.o2Percent, 50.0);
    expect(al80.volume, 11.1);
    expect(al80.startPressure, 200.0);
    expect(al80.sourceTankIndex, isNotNull);
    final o2 = await row('deco-o2');
    expect(o2.o2Percent, 100.0);
    expect(o2.volume, 7.0);
    expect(o2.sourceTankIndex, isNotNull);
  });

  /// Sidemount: two transmitters on air, the left from 210 bar and the
  /// right from 195, with the header reporting no start pressure at all.
  pigeon.ParsedDive parseTwoTransmitters() {
    pigeon.ProfileSample minute(int m) => pigeon.ProfileSample(
      timeSeconds: m * 60,
      depthMeters: 30.0,
      pressureBar: 210.0 - m * 3.0,
      tankIndex: 0,
      tankPressuresBar: [210.0 - m * 3.0, 195.0 - m * 3.0],
      gasMixIndex: 0,
    );
    return pigeon.ParsedDive(
      fingerprint: 'fp',
      dateTimeYear: 2026,
      dateTimeMonth: 11,
      dateTimeDay: 20,
      dateTimeHour: 9,
      dateTimeMinute: 0,
      dateTimeSecond: 0,
      maxDepthMeters: 30.0,
      avgDepthMeters: 20.0,
      durationSeconds: 2460,
      diveMode: 'oc',
      samples: [for (var m = 0; m <= 40; m++) minute(m)],
      tanks: [
        pigeon.TankInfo(
          index: 0,
          gasMixIndex: 0,
          startPressureBar: 208.0,
          transmitterSerial: 109623,
        ),
        pigeon.TankInfo(
          index: 1,
          gasMixIndex: 0,
          startPressureBar: 197.0,
          transmitterSerial: 180777,
        ),
      ],
      gasMixes: [pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0)],
      events: const [],
    );
  }

  test('with two transmitters and no stored start pressures, each takes '
      'the cylinder whose series starts nearest its own pressure', () async {
    Future<void> store(String id, double o2) => db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion(
            id: Value(id),
            diveId: const Value('dive-1'),
            computerId: const Value('comp-1'),
            o2Percent: Value(o2),
            hePercent: const Value(0.0),
            tankOrder: const Value(0),
          ),
        );
    await store('deco-al80', 50.0);
    await store('right', 21.0);
    await store('left', 21.0);
    await storeSeries('left');
    await storeSeries('right', start: 195.0);

    await reparse(parseTwoTransmitters());

    expect(await db.select(db.diveTanks).get(), hasLength(3));
    expect((await row('left')).transmitterSerial, '109623');
    expect((await row('right')).transmitterSerial, '180777');
    expectUntouchedDeco(await row('deco-al80'), o2: 50.0);
    expect(await seriesTankIds(), {'left', 'right'});
  });
}
