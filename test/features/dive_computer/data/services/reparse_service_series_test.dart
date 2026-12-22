import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/libdc_sample_units.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/codecs/tank_pressure_series_codec.dart';

void main() {
  late AppDatabase db;
  late ReparseService service;
  late ProfileSeriesRepository profileSeries;
  late TankPressureSeriesRepository tankSeries;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    service = ReparseService(db: db);
    profileSeries = ProfileSeriesRepository(
      database: db,
      syncRepository: SyncRepository(database: db),
    );
    tankSeries = TankPressureSeriesRepository(
      database: db,
      syncRepository: SyncRepository(database: db),
    );
  });

  tearDown(() => db.close());

  // ---------------------------------------------------------------------------
  // Helpers, copied from reparse_service_test.dart.
  // ---------------------------------------------------------------------------

  final nowMs = DateTime.utc(2026, 1, 15, 10, 0).millisecondsSinceEpoch;

  Future<void> insertDive(String id) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diveDateTime: Value(nowMs),
            notes: const Value(''),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
  }

  Future<void> insertComputer(String id) async {
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: Value(id),
            name: Value('Test Computer $id'),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
  }

  Future<void> insertSource({
    required String id,
    required String diveId,
    String? computerId,
    bool isPrimary = true,
    int? timeOffsetSeconds,
  }) async {
    final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: Value(id),
            diveId: Value(diveId),
            computerId: Value(computerId),
            isPrimary: Value(isPrimary),
            sourceFormat: const Value('dive_computer'),
            timeOffsetSeconds: Value(timeOffsetSeconds),
            importedAt: Value(now),
            createdAt: Value(now),
          ),
        );
  }

  pigeon.ParsedDive makeParsedDive({
    double maxDepthMeters = 25.0,
    double avgDepthMeters = 14.0,
    int durationSeconds = 3000,
    double? minTemperatureCelsius = 18.0,
    String? diveMode,
    String? decoAlgorithm = 'buhlmann',
    int? gfLow = 30,
    int? gfHigh = 70,
    int? decoConservatism,
    int year = 2026,
    int month = 1,
    int day = 15,
    int hour = 10,
    int minute = 0,
    int second = 0,
    List<pigeon.ProfileSample>? samples,
    List<pigeon.TankInfo>? tanks,
    List<pigeon.GasMix>? gasMixes,
    List<pigeon.DiveEvent>? events,
  }) {
    return pigeon.ParsedDive(
      fingerprint: 'test-fp',
      dateTimeYear: year,
      dateTimeMonth: month,
      dateTimeDay: day,
      dateTimeHour: hour,
      dateTimeMinute: minute,
      dateTimeSecond: second,
      maxDepthMeters: maxDepthMeters,
      avgDepthMeters: avgDepthMeters,
      durationSeconds: durationSeconds,
      minTemperatureCelsius: minTemperatureCelsius,
      samples:
          samples ??
          [
            pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0.0),
            pigeon.ProfileSample(timeSeconds: 60, depthMeters: 10.0),
          ],
      tanks: tanks ?? [],
      gasMixes: gasMixes ?? [],
      events: events ?? [],
      diveMode: diveMode,
      decoAlgorithm: decoAlgorithm,
      gfLow: gfLow,
      gfHigh: gfHigh,
      decoConservatism: decoConservatism,
    );
  }

  Future<void> apply(pigeon.ParsedDive parsed) => service.applyParsedUpdate(
    diveId: 'dive-1',
    sourceRowId: 'src-1',
    parsed: parsed,
    descriptorVendor: 'Shearwater',
    descriptorProduct: 'Perdix',
    descriptorModel: 42,
    libdivecomputerVersion: '0.8.0',
  );

  Future<void> seedDive({int? timeOffsetSeconds}) async {
    await insertDive('dive-1');
    await insertComputer('comp-1');
    await insertSource(
      id: 'src-1',
      diveId: 'dive-1',
      computerId: 'comp-1',
      timeOffsetSeconds: timeOffsetSeconds,
    );
  }

  // ---------------------------------------------------------------------------
  // Tests
  // ---------------------------------------------------------------------------

  test(
    'pre-v357 demoted edit with explicit editor history survives reparse',
    () async {
      await seedDive();
      final original = await profileSeries.insertSeries(
        diveId: 'dive-1',
        sourceId: 'src-1',
        computerId: 'comp-1',
        isPrimary: true,
        now: 200,
        samples: const [ProfileSample(timestamp: 60, depth: 10)],
      );
      final edit = await profileSeries.insertSeries(
        diveId: 'dive-1',
        sourceId: 'src-1',
        parentSeriesId: original,
        revisionKind: 'Edit: profile_editor',
        isPrimary: false,
        now: 300,
        samples: const [ProfileSample(timestamp: 60, depth: 75)],
      );
      expect(await profileSeries.parentSeriesIdOf(edit), original);
      await apply(makeParsedDive());
      expect(
        (await profileSeries.getSeriesById(edit))?.samples.single.depth,
        75,
      );
      expect(await profileSeries.parentSeriesIdOf(edit), original);
      expect(
        (await profileSeries.getSeriesById(original))?.samples.single.depth,
        10,
      );
    },
  );
  test(
    'marked first edit keeps its recorded parent on identical reparse',
    () async {
      await seedDive();
      await apply(makeParsedDive());
      final original = (await profileSeries.getIdentitiesForDive(
        'dive-1',
      )).single.id;
      await profileSeries.demoteAll('dive-1');
      final edit = await profileSeries.insertSeries(
        diveId: 'dive-1',
        sourceId: 'src-1',
        parentSeriesId: original,
        revisionKind: 'Edit: profile_editor',
        isEdit: true,
        isPrimary: true,
        now: 300,
        samples: const [ProfileSample(timestamp: 60, depth: 75)],
      );
      expect(await profileSeries.parentSeriesIdOf(edit), original);
      await apply(makeParsedDive());
      await apply(makeParsedDive());
      expect(await profileSeries.parentSeriesIdOf(edit), original);
      expect(await profileSeries.getIdentitiesForDive('dive-1'), hasLength(2));
      expect((await profileSeries.getSeriesById(edit))?.isPrimary, true);
    },
  );
  test(
    'secondary reparse keeps the chosen original ahead of its demoted edit',
    () async {
      await seedDive();
      await insertComputer('comp-2');
      await insertSource(
        id: 'src-2',
        diveId: 'dive-1',
        computerId: 'comp-2',
        isPrimary: false,
      );
      await profileSeries.insertSeries(
        diveId: 'dive-1',
        sourceId: 'src-1',
        computerId: 'comp-1',
        isEdit: false,
        samples: const [ProfileSample(timestamp: 60, depth: 5)],
      );
      final original = await profileSeries.insertSeries(
        diveId: 'dive-1',
        sourceId: 'src-2',
        computerId: 'comp-2',
        isPrimary: false,
        isEdit: false,
        activatedAt: const Value(300),
        samples: const [ProfileSample(timestamp: 60, depth: 10)],
      );
      final edit = await profileSeries.insertSeries(
        diveId: 'dive-1',
        sourceId: 'src-2',
        parentSeriesId: original,
        isPrimary: false,
        isEdit: true,
        activatedAt: const Value(200),
        samples: const [ProfileSample(timestamp: 60, depth: 75)],
      );
      await service.applyParsedUpdate(
        diveId: 'dive-1',
        sourceRowId: 'src-2',
        parsed: makeParsedDive(),
        descriptorVendor: 'Shearwater',
        descriptorProduct: 'Perdix',
        descriptorModel: 42,
        libdivecomputerVersion: '0.8.0',
      );
      final winners = await profileSeries.promoteWinnerOwnedBy(
        'dive-1',
        sourceId: 'src-2',
        computerId: 'comp-2',
      );
      expect(winners, [original]);
      expect(await profileSeries.parentSeriesIdOf(edit), original);
    },
  );

  group('tank preservation', () {
    Future<void> seedTanks() async {
      await seedDive();
      await db.customStatement(
        "UPDATE dive_data_sources SET raw_data = X'010203'",
      );
      await db
          .into(db.diveTanks)
          .insert(
            const DiveTanksCompanion(
              id: Value('tank-0'),
              diveId: Value('dive-1'),
              computerId: Value('comp-1'),
              sourceTankIndex: Value(0),
              tankOrder: Value(0),
              o2Percent: Value(32),
              startPressure: Value(215),
            ),
          );
      await db
          .into(db.diveTanks)
          .insert(
            const DiveTanksCompanion(
              id: Value('stage'),
              diveId: Value('dive-1'),
              tankOrder: Value(1),
              tankName: Value('My stage'),
            ),
          );
      await tankSeries.insertSeries(
        diveId: 'dive-1',
        tankId: 'tank-0',
        computerId: 'comp-1',
        samples: const [TankPressureSample(timestamp: 15, pressure: 180)],
      );
    }

    pigeon.ParsedDive reading({bool pressure = true}) => makeParsedDive(
      tanks: [
        pigeon.TankInfo(
          index: 0,
          gasMixIndex: 0,
          startPressureBar: pressure ? 200 : null,
        ),
      ],
      gasMixes: [pigeon.GasMix(index: 0, o2Percent: 21, hePercent: 0)],
      samples: [
        pigeon.ProfileSample(
          timeSeconds: 0,
          depthMeters: 1,
          pressureBar: pressure ? 200 : null,
          tankIndex: 0,
        ),
      ],
    );

    test('reassigned readings stay on the named cylinder', () async {
      await seedTanks();
      await TankPressureRepository(database: db).exchangeTankSources(
        diveId: 'dive-1',
        tankIdA: 'tank-0',
        tankIdB: 'stage',
      );
      await apply(reading());
      final rows = await db.select(db.diveTanks).get();
      expect(rows.map((t) => t.id), unorderedEquals(['stage', 'tank-0']));
      final stage = rows.singleWhere((t) => t.id == 'stage');
      expect(stage.tankName, 'My stage');
      expect(stage.sourceTankIndex, 0);
      expect(
        (await tankSeries.getSeriesForDive('dive-1')).single.tankId,
        'stage',
      );
    });

    test('readings only in the samples stay on the named cylinder', () async {
      // No start pressure in the tank header: the samples alone carry the
      // readings the diver moved to their own cylinder.
      await seedTanks();
      await TankPressureRepository(database: db).exchangeTankSources(
        diveId: 'dive-1',
        tankIdA: 'tank-0',
        tankIdB: 'stage',
      );
      await apply(
        makeParsedDive(
          tanks: [pigeon.TankInfo(index: 0, gasMixIndex: 0)],
          gasMixes: [pigeon.GasMix(index: 0, o2Percent: 21, hePercent: 0)],
          samples: [
            for (final (t, depth, bar) in [
              (0, 1.0, 200.0),
              (60, 10.0, 190.0),
              (120, 1.0, 180.0),
            ])
              pigeon.ProfileSample(
                timeSeconds: t,
                depthMeters: depth,
                pressureBar: bar,
                tankIndex: 0,
              ),
          ],
        ),
      );
      final rows = await db.select(db.diveTanks).get();
      expect(rows.map((t) => t.id), unorderedEquals(['stage', 'tank-0']));
      final stage = rows.singleWhere((t) => t.id == 'stage');
      expect(stage.tankName, 'My stage');
      expect(stage.sourceTankIndex, 0);
      expect(
        (await tankSeries.getSeriesForDive('dive-1')).single.tankId,
        'stage',
      );
    });

    test(
      'an unmarked cylinder takes the parse and its series is replaced',
      () async {
        // A parser fix reads 21% and 200 bar where the old parse stored 32%
        // and 215: with no mark from the diver's Save, the fix lands (#5057).
        await seedTanks();
        await apply(reading());
        final row = await (db.select(
          db.diveTanks,
        )..where((t) => t.id.equals('tank-0'))).getSingle();
        expect(row.o2Percent, 21);
        expect(row.startPressure, 200);
        final series = (await tankSeries.getSeriesForDive('dive-1')).single;
        expect(series.samples.map((s) => (s.timestamp, s.pressure)), [
          (0, 200),
        ]);
      },
    );

    test(
      'a parse without a computer cylinder drops it, its switch and series',
      () async {
        await seedTanks();
        // Unnamed: a cylinder the diver named is kept even when the parse
        // stops reading it (see reparse_service_owner_cylinders_test).
        await (db.update(
          db.diveTanks,
        )..where((t) => t.id.equals('stage'))).write(
          const DiveTanksCompanion(
            computerId: Value('comp-1'),
            sourceTankIndex: Value(1),
            tankName: Value(null),
          ),
        );
        await db
            .into(db.gasSwitches)
            .insert(
              GasSwitchesCompanion(
                id: const Value('sw'),
                diveId: const Value('dive-1'),
                tankId: const Value('stage'),
                timestamp: const Value(40),
                computerId: const Value('comp-1'),
                createdAt: Value(nowMs),
              ),
            );
        await apply(reading(pressure: false));
        expect(
          (await db.select(db.diveTanks).get()).map((t) => t.id),
          isNot(contains('stage')),
        );
        expect(await db.select(db.gasSwitches).get(), isEmpty);
        expect(await tankSeries.getSeriesForDive('dive-1'), isEmpty);
      },
    );
  });

  test(
    'applyParsedUpdate replaces the computer series with the parsed samples, '
    'offset applied',
    () async {
      await seedDive(timeOffsetSeconds: 5);
      final stale = await profileSeries.insertSeries(
        diveId: 'dive-1',
        computerId: 'comp-1',
        sourceId: 'src-1',
        samples: const [ProfileSample(timestamp: 0, depth: 99.0)],
        now: 1000,
      );
      await apply(
        makeParsedDive(
          samples: [
            pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0.0),
            pigeon.ProfileSample(timeSeconds: 30, depthMeters: 12.0),
          ],
        ),
      );
      final rows = await profileSeries.getSeriesForDive('dive-1');
      expect(rows, hasLength(1));
      expect(rows.single.id, isNot(stale));
      expect(rows.single.computerId, 'comp-1');
      expect(rows.single.sourceId, 'src-1');
      expect(rows.single.isPrimary, isTrue);
      expect(rows.single.samples.map((s) => (s.timestamp, s.depth)).toList(), [
        (5, 0.0),
        (35, 12.0),
      ]);
      final tombstones = await db.select(db.deletionLog).get();
      expect(tombstones.map((t) => (t.entityType, t.recordId)).toList(), [
        ('diveProfileSeries', stale),
      ]);
    },
  );

  test(
    'a primary single-source reparse replaces the tank pressure series',
    () async {
      await seedDive();
      await db
          .into(db.diveTanks)
          .insert(
            const DiveTanksCompanion(
              id: Value('tank-0'),
              diveId: Value('dive-1'),
              computerId: Value('comp-1'),
              tankOrder: Value(0),
              o2Percent: Value(32.0),
              hePercent: Value(0.0),
              tankRole: Value('backGas'),
            ),
          );
      final stale = await tankSeries.insertSeries(
        diveId: 'dive-1',
        tankId: 'tank-0',
        computerId: 'comp-1',
        samples: const [TankPressureSample(timestamp: 0, pressure: 999.0)],
        now: 1000,
      );
      await apply(
        makeParsedDive(
          tanks: [
            pigeon.TankInfo(index: 0, gasMixIndex: 0, volumeLiters: 12.0),
          ],
          gasMixes: [pigeon.GasMix(index: 0, o2Percent: 32.0, hePercent: 0.0)],
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 0,
              depthMeters: 0.0,
              pressureBar: 200.0,
              tankIndex: 0,
            ),
            pigeon.ProfileSample(
              timeSeconds: 60,
              depthMeters: 10.0,
              pressureBar: 150.0,
              tankIndex: 0,
            ),
          ],
        ),
      );
      final rows = await tankSeries.getSeriesForDive('dive-1');
      expect(rows, hasLength(1));
      expect(rows.single.id, isNot(stale));
      expect(rows.single.tankId, 'tank-0');
      expect(rows.single.computerId, 'comp-1');
      expect(rows.single.samples.map((s) => s.pressure), [200.0, 150.0]);
      final tombstones = await db.select(db.deletionLog).get();
      expect(
        tombstones.map((t) => (t.entityType, t.recordId)),
        contains(('tankPressureSeries', stale)),
      );
    },
  );

  test('ndl, ceiling and rbt derive from decoType exactly as the legacy row '
      'did', () async {
    await seedDive();
    await apply(
      makeParsedDive(
        samples: [
          pigeon.ProfileSample(
            timeSeconds: 0,
            depthMeters: 0.0,
            decoType: 0,
            decoTime: 600,
            rbt: 12,
          ),
          pigeon.ProfileSample(
            timeSeconds: 60,
            depthMeters: 20.0,
            decoType: 1,
            decoTime: 120,
            decoDepth: 6.0,
          ),
          pigeon.ProfileSample(
            timeSeconds: 120,
            depthMeters: 20.0,
            decoType: 2,
            decoTime: 120,
            decoDepth: 6.0,
          ),
        ],
      ),
    );
    final samples = (await profileSeries.getSeriesForDive(
      'dive-1',
    )).single.samples;
    expect(samples[0].ndl, 600);
    expect(samples[0].ceiling, isNull);
    expect(samples[0].rbt, libdcRbtToSeconds(12));
    // A safety stop is not an obligation, so it carries no ceiling (#2550);
    // a deco stop does.
    expect(samples[1].ndl, isNull);
    expect(samples[1].ceiling, isNull);
    expect(samples[1].decoType, 1);
    expect(samples[2].ceiling, 6.0);
    expect(samples[2].decoType, 2);
  });

  test('the Avelo samples reach the stored series (#4664)', () async {
    await seedDive();
    await apply(
      makeParsedDive(
        samples: [
          pigeon.ProfileSample(
            timeSeconds: 0,
            depthMeters: 3.0,
            aveloBuoyancy: -0.393,
            aveloGasRemaining: 100,
            computerRmv: 10.68,
          ),
          pigeon.ProfileSample(timeSeconds: 60, depthMeters: 9.0),
        ],
      ),
    );
    final samples = (await profileSeries.getSeriesForDive(
      'dive-1',
    )).single.samples;
    expect(samples[0].aveloBuoyancy, -0.393);
    expect(samples[0].aveloGasRemaining, 100);
    expect(samples[0].computerRmv, 10.68);
    expect(samples[1].aveloBuoyancy, isNull);
    expect(samples[1].aveloGasRemaining, isNull);
    expect(samples[1].computerRmv, isNull);
  });

  test(
    'the trim angle reaches the stored series on re-parse (#5098)',
    () async {
      await seedDive();
      await apply(
        makeParsedDive(
          samples: [
            pigeon.ProfileSample(timeSeconds: 0, depthMeters: 3.0, trim: -13.0),
            pigeon.ProfileSample(timeSeconds: 60, depthMeters: 9.0),
          ],
        ),
      );
      final samples = (await profileSeries.getSeriesForDive(
        'dive-1',
      )).single.samples;
      expect(samples[0].trim, -13.0);
      expect(samples[1].trim, isNull);
    },
  );

  test('the re-parsed series is recorded in the history as a computer '
      'import, as a download records it', () async {
    await seedDive();

    await apply(makeParsedDive());

    final revisions = await profileSeries.getRevisionsForDive('dive-1');
    expect(revisions.map((r) => r.revisionKind), ['computer_import']);
  });
}
