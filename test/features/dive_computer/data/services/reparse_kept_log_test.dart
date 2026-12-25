import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_batch_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// A log kept from a MacDive import names its computer by a display name
/// only (issue #4165). libdivecomputer lists some names twice, for computers
/// that write different layouts, and reads the wrong one without complaint.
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

  Future<void> addSource({
    String? fileFormat = 'macdiveSqlite',
    String vendor = 'Uwatec',
    String product = 'Aladin 2G',
    int model = 0x13,
  }) => db
      .into(db.diveDataSources)
      .insert(
        DiveDataSourcesCompanion(
          id: const Value('s1'),
          diveId: const Value('d1'),
          isPrimary: const Value(true),
          sourceFileFormat: Value(fileFormat),
          rawData: Value(Uint8List.fromList([1, 2, 3])),
          descriptorVendor: Value(vendor),
          descriptorProduct: Value(product),
          descriptorModel: Value(model),
          maxDepth: const Value(18),
          duration: const Value(2400),
          importedAt: Value(now),
          createdAt: Value(now),
        ),
      );

  Future<DiveDataSourcesData> source() => (db.select(
    db.diveDataSources,
  )..where((t) => t.id.equals('s1'))).getSingle();

  pigeon.ParsedDive parsed(double depth) => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 2026,
    dateTimeMonth: 1,
    dateTimeDay: 15,
    dateTimeHour: 10,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: depth,
    avgDepthMeters: depth / 2,
    durationSeconds: 2400,
    samples: [
      pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
      pigeon.ProfileSample(timeSeconds: 1200, depthMeters: depth),
      pigeon.ProfileSample(timeSeconds: 2400, depthMeters: 0),
    ],
    tanks: const [],
    gasMixes: const [],
    events: const [],
  );

  test('the twin computer that reads the log is found and recorded', () async {
    await addSource();
    final tried = <int>[];

    final result = await batch.run(
      ['d1'],
      parseFn: (vendor, product, model, raw) async {
        tried.add(model);
        return parsed(model == 0x15 ? 18.4 : 900);
      },
    );

    expect(result.succeeded, 1);
    expect(tried, [0x13, 0x15]);
    expect((await source()).maxDepth, 18.4);
    expect((await source()).descriptorModel, 0x15);
  });

  test('a twin that cannot read the log does not end the search', () async {
    await addSource();

    final result = await batch.run(
      ['d1'],
      parseFn: (vendor, product, model, raw) async =>
          model == 0x15 ? parsed(18.4) : throw Exception('bad header'),
    );

    expect(result.succeeded, 1);
    expect((await source()).descriptorModel, 0x15);
  });

  test('the model on record is asked first', () async {
    await addSource(model: 0x15);
    final tried = <int>[];

    await batch.run(
      ['d1'],
      parseFn: (vendor, product, model, raw) async {
        tried.add(model);
        return parsed(18.4);
      },
    );

    expect(tried, [0x15]);
  });

  test('a profile that cannot be this dive leaves it unchanged', () async {
    await addSource(vendor: 'Suunto', product: 'EON Steel', model: 0);

    final result = await batch.run([
      'd1',
    ], parseFn: (vendor, product, model, raw) async => parsed(900));

    expect(result.succeeded, 0);
    expect(result.failures.single.error, contains('does not fit'));
    expect((await source()).maxDepth, 18);
    expect((await source()).lastParsedAt, isNull);
  });

  test('a log no twin can read reports what the first one said', () async {
    await addSource();

    final result = await batch.run(
      ['d1'],
      parseFn: (vendor, product, model, raw) async =>
          throw Exception('model $model'),
    );

    expect(result.failures.single.error, contains('model 19'));
  });

  group('what MacDive recorded, which the diver may have corrected', () {
    Future<void> setDive(DivesCompanion values) =>
        (db.update(db.dives)..where((t) => t.id.equals('d1'))).write(values);
    Future<Dive> dive() =>
        (db.select(db.dives)..where((t) => t.id.equals('d1'))).getSingle();
    Future<void> addTank({double? start, double? end, double? volume}) => db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion(
            id: const Value('back'),
            diveId: const Value('d1'),
            tankOrder: const Value(0),
            o2Percent: const Value(32),
            startPressure: Value(start),
            endPressure: Value(end),
            volume: Value(volume),
          ),
        );
    Future<DiveTank> tank() => db.select(db.diveTanks).getSingle();

    /// The computer's own reading of the dive: air from 230 to 90 bar.
    pigeon.ParsedDive reading({bool pressureInHeader = true}) =>
        pigeon.ParsedDive(
          fingerprint: 'fp',
          dateTimeYear: 2026,
          dateTimeMonth: 1,
          dateTimeDay: 15,
          dateTimeHour: 10,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 21,
          avgDepthMeters: 11,
          durationSeconds: 3000,
          minTemperatureCelsius: 9,
          decoAlgorithm: 'buhlmann',
          gfLow: 30,
          gfHigh: 70,
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 0,
              depthMeters: 0,
              pressureBar: 230,
              tankIndex: 0,
              gasMixIndex: 0,
            ),
            pigeon.ProfileSample(
              timeSeconds: 1500,
              depthMeters: 21,
              pressureBar: 160,
              tankIndex: 0,
            ),
            pigeon.ProfileSample(
              timeSeconds: 3000,
              depthMeters: 0,
              pressureBar: 90,
              tankIndex: 0,
            ),
          ],
          tanks: [
            pigeon.TankInfo(
              index: 0,
              gasMixIndex: 0,
              volumeLiters: 12,
              startPressureBar: pressureInHeader ? 230 : null,
              endPressureBar: pressureInHeader ? 90 : null,
            ),
          ],
          gasMixes: [pigeon.GasMix(index: 0, o2Percent: 21, hePercent: 0)],
          events: const [],
        );
    Future<ReparseBatchResult> decode(pigeon.ParsedDive log) =>
        batch.run(['d1'], parseFn: (vendor, product, model, raw) async => log);

    Future<void> seedCorrectedDive() async {
      await addSource(vendor: 'Suunto', product: 'EON Steel', model: 0);
      await setDive(
        const DivesCompanion(
          maxDepth: Value(18),
          avgDepth: Value(9),
          runtime: Value(2400),
          waterTemp: Value(14),
          decoAlgorithm: Value('RGBM'),
        ),
      );
    }

    test('stays when the log is decoded, and the log fills the gaps', () async {
      await seedCorrectedDive();

      expect((await decode(reading())).succeeded, 1);

      final stored = await dive();
      expect((stored.maxDepth, stored.avgDepth), (18, 9));
      expect(stored.runtime, 2400);
      expect(stored.waterTemp, 14);
      expect(stored.decoAlgorithm, 'RGBM');
      expect((stored.gradientFactorLow, stored.gradientFactorHigh), (30, 70));
      final start = stored.entryTime ?? stored.diveDateTime;
      expect(stored.exitTime, start + 2400 * 1000);
      expect(stored.bottomTime, lessThanOrEqualTo(2400));
      expect(await db.select(db.diveProfileSeries).get(), hasLength(1));
      // The source records what the computer itself read.
      expect((await source()).maxDepth, 21);
    });

    test('stays at every later re-parse too', () async {
      await seedCorrectedDive();
      await addTank(start: 200, end: 50, volume: 15);

      await decode(reading());
      await decode(reading());

      final stored = await dive();
      expect((stored.maxDepth, stored.runtime), (18, 2400));
      expect((stored.waterTemp, stored.decoAlgorithm), (14, 'RGBM'));
      final cylinder = await tank();
      expect((cylinder.startPressure, cylinder.endPressure), (200, 50));
      expect((cylinder.o2Percent, cylinder.volume), (32, 15));
    });

    test("a cylinder's pressures stay when only the samples carry "
        'them', () async {
      await seedCorrectedDive();
      await addTank(start: 200, end: 50);

      await decode(reading(pressureInHeader: false));
      await decode(reading(pressureInHeader: false));

      final cylinder = await tank();
      expect((cylinder.startPressure, cylinder.endPressure), (200, 50));
      expect(cylinder.volume, 12, reason: 'MacDive had no size');
    });

    test('a dive MacDive knew nothing about takes the log whole', () async {
      await addSource(vendor: 'Suunto', product: 'EON Steel', model: 0);
      await addTank();

      await decode(reading());

      final stored = await dive();
      expect((stored.maxDepth, stored.runtime), (21, 3000));
      expect((stored.waterTemp, stored.decoAlgorithm), (9, 'buhlmann'));
      expect((await tank()).startPressure, 230);
    });

    test('a Shearwater export gives way to its log, as its import '
        'does', () async {
      await seedCorrectedDive();
      await (db.update(db.diveDataSources)).write(
        const DiveDataSourcesCompanion(sourceFileFormat: Value('shearwaterDb')),
      );

      await decode(reading());

      expect((await dive()).maxDepth, 21);
    });
  });

  test("a download's own computer is taken at its word", () async {
    await addSource(fileFormat: null);
    final tried = <int>[];

    final result = await batch.run(
      ['d1'],
      parseFn: (vendor, product, model, raw) async {
        tried.add(model);
        return parsed(120);
      },
    );

    expect(result.succeeded, 1);
    expect(tried, [0x13]);
    expect((await source()).maxDepth, 120);
  });
}
