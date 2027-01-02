import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/bulk_primary_source_service.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';

import '../../../../helpers/test_database.dart';

/// What a bulk primary source switch leaves alone because the diver entered
/// it, with or without a hand-set mark (issue #6318).
void main() {
  late AppDatabase db;
  final start = DateTime.utc(2026, 5, 7, 14).millisecondsSinceEpoch;

  Future<void> addSource(
    String computerId, {
    bool primary = false,
    DiveDataSourcesCompanion figures = const DiveDataSourcesCompanion(),
    List<ProfileSample> samples = const [],
  }) async {
    await db
        .into(db.diveDataSources)
        .insert(
          figures.copyWith(
            id: Value('s-$computerId'),
            diveId: const Value('d1'),
            computerId: Value(computerId),
            isPrimary: Value(primary),
            entryTime: Value(DateTime.fromMillisecondsSinceEpoch(start)),
            importedAt: Value(DateTime.utc(2026)),
            createdAt: Value(DateTime.utc(2026)),
          ),
        );
    if (samples.isEmpty) return;
    await ProfileSeriesRepository().insertSeries(
      diveId: 'd1',
      computerId: computerId,
      sourceId: 's-$computerId',
      isPrimary: primary,
      samples: samples,
      now: 1000,
    );
  }

  setUp(() async {
    db = await setUpTestDatabase();
    for (final id in ['file', 'dc', 'third']) {
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion.insert(
              id: id,
              name: id,
              createdAt: start,
              updatedAt: start,
            ),
          );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<void> addDive(DivesCompanion values) => db
      .into(db.dives)
      .insert(
        values.copyWith(
          id: const Value('d1'),
          diveDateTime: Value(start),
          entryTime: Value(start),
          createdAt: Value(start),
          updatedAt: Value(start),
        ),
      );

  Future<Dive> switchTo(String computerId) async {
    final result = await BulkPrimarySourceService(
      DiveRepository(),
    ).apply([(diveId: 'd1', sourceId: 's-$computerId')]);
    expect(result.switched, ['d1']);
    return db.select(db.dives).getSingle();
  }

  test('a value typed where no source had one stays, and is marked', () async {
    await addDive(
      const DivesCompanion(
        waterTemp: Value(24),
        maxDepth: Value(20),
        runtime: Value(2400),
        gradientFactorLow: Value(45),
      ),
    );
    await addSource('file', primary: true);
    await addSource(
      'dc',
      figures: const DiveDataSourcesCompanion(
        waterTemp: Value(21),
        maxDepth: Value(30),
        duration: Value(3000),
        gradientFactorLow: Value(30),
        gradientFactorHigh: Value(70),
      ),
    );

    final row = await switchTo('dc');

    expect(row.waterTemp, 24);
    expect(row.maxDepth, 20);
    expect(row.runtime, 2400);
    expect(row.gradientFactorLow, 45);
    expect(row.gradientFactorHigh, isNull);
    for (final field in [
      'waterTemp',
      'maxDepth',
      'runtime',
      'gradientFactorLow',
    ]) {
      expect(row.handSetFields, contains('"$field"'));
    }
  });

  test('a value carried over from a source that left is not taken for the '
      "diver's", () async {
    await addDive(const DivesCompanion(waterTemp: Value(24)));
    await addSource(
      'file',
      primary: true,
      figures: const DiveDataSourcesCompanion(waterTemp: Value(24)),
    );
    await addSource('dc');
    await addSource(
      'third',
      figures: const DiveDataSourcesCompanion(waterTemp: Value(21)),
    );

    expect((await switchTo('dc')).waterTemp, 24);
    final row = await switchTo('third');

    expect(row.waterTemp, 21);
    expect(row.handSetFields, isNull);
  });

  test("a depth read off the source's own profile is not taken for the "
      "diver's", () async {
    await addDive(
      const DivesCompanion(maxDepth: Value(20), avgDepth: Value(10)),
    );
    await addSource(
      'file',
      primary: true,
      samples: const [
        ProfileSample(timestamp: 0, depth: 0),
        ProfileSample(timestamp: 60, depth: 20),
      ],
    );
    await addSource(
      'dc',
      figures: const DiveDataSourcesCompanion(
        maxDepth: Value(30),
        avgDepth: Value(15),
      ),
    );

    final row = await switchTo('dc');

    expect(row.maxDepth, 30);
    expect(row.avgDepth, 15);
    expect(row.handSetFields, isNull);
  });

  test('an older correction survives a switch there and back', () async {
    await addDive(const DivesCompanion(waterTemp: Value(18)));
    await addSource(
      'file',
      primary: true,
      figures: const DiveDataSourcesCompanion(waterTemp: Value(22)),
    );
    await addSource('dc');

    expect((await switchTo('dc')).waterTemp, 18);
    expect((await switchTo('file')).waterTemp, 18);
  });

  test('a surface interval the diver entered stays', () async {
    await addDive(const DivesCompanion(surfaceIntervalSeconds: Value(95 * 60)));
    await addSource('file', primary: true);
    await addSource(
      'dc',
      figures: const DiveDataSourcesCompanion(surfaceInterval: Value(3600)),
    );

    expect((await switchTo('dc')).surfaceIntervalSeconds, 95 * 60);
  });

  test(
    "a surface interval the source reported becomes the new source's",
    () async {
      await addDive(const DivesCompanion(surfaceIntervalSeconds: Value(7200)));
      await addSource(
        'file',
        primary: true,
        figures: const DiveDataSourcesCompanion(surfaceInterval: Value(7200)),
      );
      await addSource(
        'dc',
        figures: const DiveDataSourcesCompanion(surfaceInterval: Value(3600)),
      );

      expect((await switchTo('dc')).surfaceIntervalSeconds, 3600);
    },
  );

  test('one deco setting the diver set keeps the whole set', () async {
    await addDive(
      const DivesCompanion(
        decoAlgorithm: Value('buhlmann'),
        gradientFactorLow: Value(80),
        gradientFactorHigh: Value(85),
        decoConservatism: Value(1),
        handSetFields: Value('["gradientFactorLow"]'),
      ),
    );
    await addSource(
      'file',
      primary: true,
      figures: const DiveDataSourcesCompanion(
        decoAlgorithm: Value('buhlmann'),
        gradientFactorLow: Value(50),
        gradientFactorHigh: Value(85),
      ),
    );
    await addSource(
      'dc',
      figures: const DiveDataSourcesCompanion(
        decoAlgorithm: Value('vpm'),
        gradientFactorLow: Value(30),
        gradientFactorHigh: Value(70),
      ),
    );

    final row = await switchTo('dc');

    expect(row.decoAlgorithm, 'buhlmann');
    expect(row.gradientFactorLow, 80);
    expect(row.gradientFactorHigh, 85);
    expect(row.decoConservatism, 1);
    // Only the one the diver set is marked as theirs.
    expect(row.handSetFields, '["gradientFactorLow"]');
  });

  test('the bottom time never exceeds a runtime the diver set', () async {
    await addDive(
      const DivesCompanion(
        runtime: Value(2400),
        handSetFields: Value('["runtime"]'),
      ),
    );
    await addSource('file', primary: true);
    await addSource(
      'dc',
      figures: const DiveDataSourcesCompanion(duration: Value(3120)),
      samples: const [
        ProfileSample(timestamp: 0, depth: 0),
        ProfileSample(timestamp: 120, depth: 30),
        ProfileSample(timestamp: 2700, depth: 30),
        ProfileSample(timestamp: 3120, depth: 0),
      ],
    );

    final row = await switchTo('dc');

    expect(row.runtime, 2400);
    expect(row.bottomTime, 2400);
  });
}
