import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';

import '../../../../helpers/test_database.dart';

/// "Set as primary" takes the new primary's summary under the rules a
/// promotion, a split and an uncombine share (source_summary_carry.dart): a
/// glitched temperature stays off the dive, the deco settings come as one
/// computer's set, an average the row lacks comes from its own samples, and
/// a value the row does not report stays the dive's. A hand-set mark stays
/// only on a value the switch left as it was.
void main() {
  late AppDatabase db;
  final baseTime = DateTime.utc(2026, 5, 7, 14, 6).millisecondsSinceEpoch;

  setUp(() async {
    db = await setUpTestDatabase();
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
            surfaceIntervalSeconds: const Value(3600),
            cnsEnd: const Value(30.0),
            otu: const Value(40.0),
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
            maxDepth: const Value(21.7),
            avgDepth: const Value(15.0),
            waterTemp: const Value(24.0),
            decoAlgorithm: const Value('Buhlmann ZHL-16C'),
            gradientFactorLow: const Value(30),
            gradientFactorHigh: const Value(70),
            surfaceInterval: const Value(3600),
            cns: const Value(30.0),
            otu: const Value(40.0),
            entryTime: Value(DateTime.fromMillisecondsSinceEpoch(baseTime)),
            importedAt: Value(DateTime.utc(2026, 1, 1)),
            createdAt: Value(DateTime.utc(2026, 1, 1)),
          ),
        );
    // dc-b's temperature sensor glitched, it reported only a low gradient
    // factor, and its row carries no depths, interval or exposure. It
    // started 30 s after dc-a, which consolidation recorded.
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
            timeOffsetSeconds: const Value(30),
            entryTime: Value(
              DateTime.fromMillisecondsSinceEpoch(baseTime + 30 * 1000),
            ),
            importedAt: Value(DateTime.utc(2026, 1, 2)),
            createdAt: Value(DateTime.utc(2026, 1, 2)),
          ),
        );
    final profileSeries = ProfileSeriesRepository();
    await profileSeries.insertSeries(
      diveId: 'dive-1',
      computerId: 'dc-a',
      sourceId: 'src-a',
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
      sourceId: 'src-b',
      isPrimary: false,
      samples: const [
        ProfileSample(timestamp: 30, depth: 0.0),
        ProfileSample(timestamp: 90, depth: 20.0),
        ProfileSample(timestamp: 150, depth: 20.0),
        ProfileSample(timestamp: 210, depth: 0.0),
      ],
      now: 1000,
    );
  });

  tearDown(tearDownTestDatabase);

  Future<Dive> dive() =>
      (db.select(db.dives)..where((t) => t.id.equals('dive-1'))).getSingle();

  Future<void> setPrimary(String sourceId) => DiveRepository()
      .setPrimaryDataSource(diveId: 'dive-1', computerReadingId: sourceId);

  test(
    'takes the new primary\'s summary under the shared carry rules',
    () async {
      await setPrimary('src-b');

      final row = await dive();
      expect(row.diveComputerModel, isNull);
      expect(row.waterTemp, 24.0, reason: 'the 85 degree glitch stays off');
      expect(row.decoAlgorithm, isNull, reason: "dc-b's set, not dc-a's");
      expect(row.gradientFactorLow, 40);
      expect(row.gradientFactorHigh, isNull, reason: "dc-b's set, not dc-a's");
      expect(
        row.decoConservatism,
        isNull,
        reason: "dc-a's, which is not shown",
      );
      // 0, 20, 20 and 0 m a minute apart: weighted by time, as a download
      // derives it, not the plain mean of the four samples (10 m).
      expect(
        row.avgDepth,
        closeTo(40 / 3, 0.001),
        reason: "the time-weighted mean of dc-b's own samples",
      );
      expect(row.maxDepth, 21.7, reason: 'dc-b reports none');
      expect(row.surfaceIntervalSeconds, 3600, reason: 'dc-b reports none');
      expect(row.cnsEnd, 30.0, reason: 'dc-b reports none');
      expect(row.otu, 40.0, reason: 'dc-b reports none');
    },
  );

  test('a mark stays only on a value the switch left as it was', () async {
    await db.customStatement(
      "UPDATE dives SET hand_set_fields = "
      "'[\"decoConservatism\",\"waterTemp\"]' WHERE id = 'dive-1'",
    );

    await setPrimary('src-b');

    final row = await dive();
    expect(row.waterTemp, 24.0);
    expect(row.decoConservatism, isNull);
    expect(row.handSetFields, '["waterTemp"]');
  });

  // Guard, not a failing case: a switch keeps every strand on the dive, so
  // the dive's zero stays where it was and nothing on the timeline moves.
  test('leaves the timeline where it was', () async {
    await setPrimary('src-b');

    final row = await dive();
    expect(row.diveDateTime, baseTime);
    final series = await ProfileSeriesRepository().getSeriesForDive('dive-1');
    final b = series.firstWhere((s) => s.computerId == 'dc-b');
    expect(b.samples.first.timestamp, 30);
    final sources = await db.select(db.diveDataSources).get();
    expect(
      {for (final s in sources) s.id: s.timeOffsetSeconds ?? 0},
      {'src-a': 0, 'src-b': 30},
    );
  });
}
