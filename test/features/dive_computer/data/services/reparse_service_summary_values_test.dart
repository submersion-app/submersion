import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/utils/time_weighted_mean.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';

/// The dive summary a re-parse writes agrees with the one the download wrote
/// from the same bytes: the average depth falls back to the samples, an
/// implausible water temperature stays off the dive, and a parse reporting no
/// deco settings leaves the ones a planned-dive fill stored.
void main() {
  late AppDatabase db;
  late ReparseService service;

  final nowMs = DateTime.utc(2026, 1, 15, 10, 0).millisecondsSinceEpoch;
  final startMs = DateTime.utc(2025, 6, 1, 9, 30).millisecondsSinceEpoch;

  // A square profile: 1 minute down to 20 m, 29 minutes there, 1 minute up.
  final samples = [
    pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
    pigeon.ProfileSample(timeSeconds: 60, depthMeters: 20),
    pigeon.ProfileSample(timeSeconds: 1800, depthMeters: 20),
    pigeon.ProfileSample(timeSeconds: 1860, depthMeters: 0),
  ];
  final sampleMean = timeWeightedMean(
    samples,
    time: (s) => s.timeSeconds,
    value: (s) => s.depthMeters,
  )!;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    service = ReparseService(db: db);
    final profileSeries = ProfileSeriesRepository(
      database: db,
      syncRepository: SyncRepository(database: db),
    );

    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value('comp-1'),
            name: const Value('Perdix'),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    // The values a planned-dive fill stores when the computer reports no
    // deco settings: the plan's, on the dive and on its source row alike.
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(startMs),
            entryTime: Value(startMs),
            maxDepth: const Value(20),
            avgDepth: Value(sampleMean),
            runtime: const Value(1860),
            waterTemp: const Value(18),
            gradientFactorLow: const Value(30),
            gradientFactorHigh: const Value(70),
            decoAlgorithm: const Value('buhlmann'),
            decoConservatism: const Value(2),
            notes: const Value(''),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    final importedAt = DateTime.fromMillisecondsSinceEpoch(nowMs);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-1'),
            diveId: const Value('dive-1'),
            computerId: const Value('comp-1'),
            isPrimary: const Value(true),
            sourceFormat: const Value('dive_computer'),
            maxDepth: const Value(20),
            avgDepth: Value(sampleMean),
            duration: const Value(1860),
            waterTemp: const Value(18),
            gradientFactorLow: const Value(30),
            gradientFactorHigh: const Value(70),
            decoAlgorithm: const Value('buhlmann'),
            entryTime: Value(DateTime.fromMillisecondsSinceEpoch(startMs)),
            descriptorVendor: const Value('Shearwater'),
            descriptorProduct: const Value('Perdix'),
            descriptorModel: const Value(5),
            rawData: Value(Uint8List.fromList([1, 2, 3])),
            importedAt: Value(importedAt),
            createdAt: Value(importedAt),
          ),
        );
    await profileSeries.insertSeries(
      id: 'prof-1',
      diveId: 'dive-1',
      computerId: 'comp-1',
      sourceId: 'src-1',
      isPrimary: true,
      samples: [
        for (final s in samples)
          ProfileSample(timestamp: s.timeSeconds, depth: s.depthMeters),
      ],
      now: 1000,
    );
  });

  tearDown(() => db.close());

  pigeon.ParsedDive parsedWith({
    double avgDepthMeters = 0,
    double? minTemperatureCelsius,
    int? gfLow,
    int? gfHigh,
    String? decoAlgorithm,
    int? decoConservatism,
  }) => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 0,
    dateTimeMonth: 0,
    dateTimeDay: 0,
    dateTimeHour: 0,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: 20,
    avgDepthMeters: avgDepthMeters,
    durationSeconds: 1860,
    minTemperatureCelsius: minTemperatureCelsius,
    gfLow: gfLow,
    gfHigh: gfHigh,
    decoAlgorithm: decoAlgorithm,
    decoConservatism: decoConservatism,
    samples: samples,
    tanks: const [],
    gasMixes: const [],
    events: const [],
  );

  Future<void> reparse(pigeon.ParsedDive parsed) => service.applyParsedUpdate(
    diveId: 'dive-1',
    sourceRowId: 'src-1',
    parsed: parsed,
    descriptorVendor: 'Shearwater',
    descriptorProduct: 'Perdix',
    descriptorModel: 5,
    libdivecomputerVersion: '0.9.0',
    registerTransmitters: false,
  );

  Future<Dive> dive() => db.select(db.dives).getSingle();
  Future<DiveDataSourcesData> source() =>
      db.select(db.diveDataSources).getSingle();

  group('average depth', () {
    test('a computer reporting none takes the mean of its samples, as the '
        'download does', () async {
      // Shearwater, Suunto D9, Uwatec and most Mares parsers report no
      // average depth: libdivecomputer leaves the field at 0.
      await reparse(parsedWith());

      expect((await dive()).avgDepth, closeTo(sampleMean, 1e-9));
      expect((await source()).avgDepth, closeTo(sampleMean, 1e-9));
    });

    test('a reported average depth is written as reported', () async {
      await reparse(parsedWith(avgDepthMeters: 12.5));

      expect((await dive()).avgDepth, 12.5);
      expect((await source()).avgDepth, 12.5);
    });
  });

  group('water temperature', () {
    test('an implausible reading stays off the dive, as a download keeps it '
        'off, while the source row records it', () async {
      await reparse(parsedWith(minTemperatureCelsius: -12));

      expect((await dive()).waterTemp, 18);
      expect((await source()).waterTemp, -12);
    });

    test('a plausible reading is written onto the dive', () async {
      await reparse(parsedWith(minTemperatureCelsius: 21));

      expect((await dive()).waterTemp, 21);
      expect((await source()).waterTemp, 21);
    });
  });

  group('deco settings', () {
    test('a parse reporting none leaves the planned-dive fill\'s values on '
        'the dive and its source row', () async {
      await reparse(parsedWith());

      final d = await dive();
      expect(d.gradientFactorLow, 30);
      expect(d.gradientFactorHigh, 70);
      expect(d.decoAlgorithm, 'buhlmann');
      expect(d.decoConservatism, 2);
      final s = await source();
      expect(s.gradientFactorLow, 30);
      expect(s.gradientFactorHigh, 70);
      expect(s.decoAlgorithm, 'buhlmann');
    });

    test(
      'a parse reporting any of them writes the whole set, so no dive '
      'carries one computer\'s factors beside another\'s algorithm',
      () async {
        await reparse(parsedWith(gfLow: 40, gfHigh: 85));

        final d = await dive();
        expect(d.gradientFactorLow, 40);
        expect(d.gradientFactorHigh, 85);
        expect(d.decoAlgorithm, isNull);
        expect(d.decoConservatism, isNull);
        final s = await source();
        expect(s.gradientFactorLow, 40);
        expect(s.gradientFactorHigh, 85);
        expect(s.decoAlgorithm, isNull);
      },
    );
  });
}
