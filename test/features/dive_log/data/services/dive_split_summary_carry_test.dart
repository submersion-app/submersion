import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/dive_split_service.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';

import '../../../../helpers/test_database.dart';

/// A dive rebuilt from one of its sources (the new dive a split makes, and
/// the dive a split leaves when its primary goes) takes that source's
/// summary, as a download writes one: a glitched temperature stays off the
/// dive, the deco settings come as one computer's set, and an average the
/// source row lacks comes from its own samples, never from the recording
/// that left.
void main() {
  late AppDatabase db;
  late DiveSplitService service;
  final baseTime = DateTime.utc(2026, 5, 7, 14, 6).millisecondsSinceEpoch;

  setUp(() async {
    db = await setUpTestDatabase();
    service = DiveSplitService(DiveRepository());
    for (final id in ['dc-a', 'dc-b']) {
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion(
              id: Value(id),
              name: Value(id),
              createdAt: Value(baseTime),
              updatedAt: Value(baseTime),
            ),
          );
    }
    // The dive shows dc-a's recording: its temperature, its Buhlmann set
    // with a conservatism, and its average.
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(baseTime),
            computerId: const Value('dc-a'),
            entryTime: Value(baseTime),
            exitTime: Value(baseTime + 56 * 60 * 1000),
            maxDepth: const Value(21.7),
            avgDepth: const Value(15.0),
            waterTemp: const Value(24.0),
            decoAlgorithm: const Value('Buhlmann ZHL-16C'),
            gradientFactorLow: const Value(30),
            gradientFactorHigh: const Value(70),
            decoConservatism: const Value(2),
            createdAt: Value(baseTime),
            updatedAt: Value(baseTime),
          ),
        );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-a'),
            diveId: const Value('dive-1'),
            computerId: const Value('dc-a'),
            isPrimary: const Value(true),
            avgDepth: const Value(15.0),
            waterTemp: const Value(24.0),
            decoAlgorithm: const Value('Buhlmann ZHL-16C'),
            gradientFactorLow: const Value(30),
            gradientFactorHigh: const Value(70),
            importedAt: Value(DateTime.utc(2026, 1, 1)),
            createdAt: Value(DateTime.utc(2026, 1, 1)),
          ),
        );
    // dc-b's temperature sensor glitched, it reported only a low gradient
    // factor, and its row carries no average.
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-b'),
            diveId: const Value('dive-1'),
            computerId: const Value('dc-b'),
            isPrimary: const Value(false),
            waterTemp: const Value(85.0),
            gradientFactorLow: const Value(40),
            importedAt: Value(DateTime.utc(2026, 1, 2)),
            createdAt: Value(DateTime.utc(2026, 1, 2)),
          ),
        );
    final profileSeries = ProfileSeriesRepository();
    await profileSeries.insertSeries(
      diveId: 'dive-1',
      computerId: 'dc-a',
      isPrimary: true,
      samples: const [
        ProfileSample(timestamp: 0, depth: 0.0),
        ProfileSample(timestamp: 60, depth: 21.7),
      ],
      now: 1000,
    );
    await profileSeries.insertSeries(
      diveId: 'dive-1',
      computerId: 'dc-b',
      isPrimary: false,
      samples: const [
        ProfileSample(timestamp: 0, depth: 0.0),
        ProfileSample(timestamp: 60, depth: 20.0),
        ProfileSample(timestamp: 120, depth: 20.0),
        ProfileSample(timestamp: 180, depth: 0.0),
      ],
      now: 1000,
    );
  });

  tearDown(tearDownTestDatabase);

  Future<Dive> dive(String id) =>
      (db.select(db.dives)..where((t) => t.id.equals(id))).getSingle();

  void expectDcBSummary(Dive row) {
    expect(row.waterTemp, 24.0, reason: 'the 85 °C glitch stays off the dive');
    expect(row.decoAlgorithm, isNull, reason: "dc-b's set, not dc-a's");
    expect(row.gradientFactorLow, 40);
    expect(row.gradientFactorHigh, isNull, reason: "dc-b's set, not dc-a's");
    expect(row.decoConservatism, isNull, reason: "dc-a's, which left");
    // 0, 20, 20 and 0 m a minute apart: weighted by time, as a download
    // derives it, not the plain mean of the four samples (10 m).
    expect(
      row.avgDepth,
      closeTo(40 / 3, 0.001),
      reason: "the time-weighted mean of dc-b's own samples",
    );
  }

  test('the dive a split makes from a source takes its summary', () async {
    final newDiveId = await service.split(diveId: 'dive-1', sourceId: 'src-b');

    expectDcBSummary(await dive(newDiveId));
  });

  test('a promotion that moves the dive a split leaves to the next day '
      'stretches its trip, as the editor\'s Save does', () async {
    // The last dive of a trip that ends on the 10th, at 23:58; dc-b started
    // five minutes later, on the 11th.
    await db
        .into(db.trips)
        .insert(
          TripsCompanion.insert(
            id: 'trip-1',
            name: 'Roatan',
            startDate: Value(DateTime(2026, 3, 5).millisecondsSinceEpoch),
            endDate: Value(DateTime(2026, 3, 10).millisecondsSinceEpoch),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await (db.update(db.dives)..where((t) => t.id.equals('dive-1'))).write(
      DivesCompanion(
        tripId: const Value('trip-1'),
        diveDateTime: Value(
          DateTime.utc(2026, 3, 10, 23, 58).millisecondsSinceEpoch,
        ),
        entryTime: const Value(null),
        exitTime: const Value(null),
      ),
    );
    await (db.update(db.diveDataSources)..where((t) => t.id.equals('src-b')))
        .write(const DiveDataSourcesCompanion(timeOffsetSeconds: Value(300)));

    await service.split(diveId: 'dive-1', sourceId: 'src-a');

    expect(
      (await dive('dive-1')).diveDateTime,
      DateTime.utc(2026, 3, 11, 0, 3).millisecondsSinceEpoch,
    );
    final trip = await (db.select(
      db.trips,
    )..where((t) => t.id.equals('trip-1'))).getSingle();
    expect(trip.endDate, DateTime(2026, 3, 11).millisecondsSinceEpoch);
  });

  test('the dive a split leaves takes the summary of the source it '
      'promotes', () async {
    await service.split(diveId: 'dive-1', sourceId: 'src-a');

    expectDcBSummary(await dive('dive-1'));
  });
}
