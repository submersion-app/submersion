import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';

import '../../../../helpers/test_database.dart';

/// A resync writes what the first import of the same file wrote: every
/// profile channel the import stores, the import's bottom time, and no
/// blanking of deco settings the file never carried.
void main() {
  late AppDatabase db;
  const diveId = 'dive-1';
  final now = DateTime(2026, 12, 12);

  setUp(() async {
    db = await setUpTestDatabase();
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: 1000,
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  Future<Dive> dive() => db.select(db.dives).getSingle();

  Future<void> resync(Map<String, dynamic> diveData) => DiveReimportService(
    db: db,
  ).applyReimport(diveId: diveId, diveData: diveData, now: now);

  group('profile channels', () {
    test('a rebreather and deco sample keeps every channel the import '
        'stores', () async {
      await resync({
        'dateTime': DateTime(2026, 9, 1, 9),
        'profile': [
          {'timestamp': 0, 'depth': 0.0},
          {
            'timestamp': 60,
            'depth': 30.0,
            'setpoint': 1.3,
            'ppO2': 1.28,
            'o2Sensor1': 1.27,
            'o2Sensor2': 1.29,
            'o2Sensor3': 1.30,
            'o2SensorMv1': 52,
            'o2SensorMv2': 53,
            'o2SensorMv3': 54,
            'rbt': 1200,
            'decoType': 2,
          },
          {'timestamp': 120, 'depth': 0.0},
        ],
      });

      final series = await ProfileSeriesRepository(
        database: db,
        syncRepository: SyncRepository(database: db),
      ).getSeriesForDive(diveId);
      final sample = series.single.samples[1];
      expect(sample.setpoint, 1.3);
      expect(sample.ppO2, 1.28);
      expect(sample.o2Sensor1, 1.27);
      expect(sample.o2Sensor2, 1.29);
      expect(sample.o2Sensor3, 1.30);
      expect(sample.o2SensorMv1, 52);
      expect(sample.o2SensorMv2, 53);
      expect(sample.o2SensorMv3, 54);
      expect(sample.rbt, 1200);
      expect(sample.decoType, 2);
    });
  });

  group('deco settings', () {
    setUp(() async {
      await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
        const DivesCompanion(
          decoAlgorithm: Value('buhlmann'),
          gradientFactorLow: Value(30),
          gradientFactorHigh: Value(70),
          decoConservatism: Value(2),
        ),
      );
    });

    test('a file reporting none leaves the stored ones', () async {
      await resync({'dateTime': DateTime(2026, 9, 1, 9), 'maxDepth': 20.0});

      final d = await dive();
      expect(d.decoAlgorithm, 'buhlmann');
      expect(d.gradientFactorLow, 30);
      expect(d.gradientFactorHigh, 70);
      expect(d.decoConservatism, 2);
    });

    test('a file reporting any of them writes the set, as a computer '
        're-parse does', () async {
      await resync({
        'dateTime': DateTime(2026, 9, 1, 9),
        'maxDepth': 20.0,
        'gradientFactorLow': 40,
        'gradientFactorHigh': 85,
      });

      final d = await dive();
      expect(d.gradientFactorLow, 40);
      expect(d.gradientFactorHigh, 85);
      expect(d.decoAlgorithm, isNull);
    });

    test(
      'conservatism, which no file format carries, is left as stored',
      () async {
        await resync({
          'dateTime': DateTime(2026, 9, 1, 9),
          'maxDepth': 20.0,
          'gradientFactorLow': 40,
          'gradientFactorHigh': 85,
        });

        expect((await dive()).decoConservatism, 2);
      },
    );
  });

  group('bottom time', () {
    test('is bounded by the runtime, as the import bounds it', () async {
      // The recording runs on at depth after the file's runtime ends, the
      // shape issue #1642 bounded on import.
      await resync({
        'dateTime': DateTime(2026, 9, 1, 9),
        'runtime': const Duration(seconds: 600),
        'profile': [
          {'timestamp': 0, 'depth': 0.0},
          {'timestamp': 60, 'depth': 20.0},
          {'timestamp': 1200, 'depth': 20.0},
          {'timestamp': 1260, 'depth': 0.0},
        ],
      });

      expect((await dive()).bottomTime, lessThanOrEqualTo(600));
    });

    test('is not the runtime when neither a stated value, the profile nor '
        'a duration gives one', () async {
      await resync({
        'dateTime': DateTime(2026, 9, 1, 9),
        'runtime': const Duration(minutes: 45),
      });

      expect((await dive()).bottomTime, isNull);
    });
  });
}
