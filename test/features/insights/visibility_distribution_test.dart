import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late InsightsRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = InsightsRepository();
  });

  tearDown(() {
    DatabaseService.instance.resetForTesting();
  });

  var seq = 0;
  Future<void> seedDive({
    double? meters,
    String? bucket,
    double? min,
    double? max,
    String? waterType,
    String? siteId,
  }) async {
    seq++;
    await db.customStatement(
      'INSERT INTO dives (id, dive_date_time, visibility, visibility_meters, '
      'visibility_min_meters, visibility_max_meters, water_type, site_id, '
      'created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, 0)',
      [
        'dive-$seq',
        DateTime.utc(2026, 1, seq.clamp(1, 28)).millisecondsSinceEpoch,
        bucket,
        meters,
        min,
        max,
        waterType,
        siteId,
      ],
    );
  }

  Future<void> seedSite(String id, String waterType) => db.customStatement(
    'INSERT INTO dive_sites (id, name, water_type, created_at, updated_at) '
    'VALUES (?, ?, ?, 0, 0)',
    [id, id, waterType],
  );

  Map<String, int> countsByLabel(List<DistributionSegment> segments) => {
    for (final s in segments) s.label: s.count,
  };

  test('measured dives bin by the supplied calibration', () async {
    await seedDive(meters: 6);
    await seedDive(meters: 13);

    final segments = await repository.getVisibilityDistribution(
      scales: const VisibilityScales.uniform(VisibilityScale.coldWater),
    );

    expect(countsByLabel(segments), {'good': 1, 'excellent': 1});
  });

  test('the same data re-bins under a different calibration', () async {
    await seedDive(meters: 6);
    await seedDive(meters: 13);

    final segments = await repository.getVisibilityDistribution(
      scales: const VisibilityScales.uniform(VisibilityScale.tropical),
    );

    // Under tropical both fall in moderate: same dives, different reading.
    expect(countsByLabel(segments), {'moderate': 2});
  });

  test(
    'legacy dives form their own segment, never merged into a band',
    () async {
      await seedDive(meters: 6);
      await seedDive(bucket: 'moderate');

      final segments = await repository.getVisibilityDistribution(
        scales: const VisibilityScales.uniform(VisibilityScale.coldWater),
      );

      final counts = countsByLabel(segments);
      expect(counts['good'], 1);
      expect(
        counts['legacy_moderate'],
        1,
        reason:
            'a bucket does not say where in its range the dive fell, so it '
            'cannot be assigned a calibrated adjective',
      );
    },
  );

  test(
    'a measured dive that also has a bucket counts once, as measured',
    () async {
      await seedDive(meters: 6, bucket: 'moderate');

      final segments = await repository.getVisibilityDistribution(
        scales: const VisibilityScales.uniform(VisibilityScale.coldWater),
      );

      expect(countsByLabel(segments), {'good': 1});
    },
  );

  test('dives with neither value are excluded', () async {
    await seedDive(meters: 6);
    await seedDive();

    final segments = await repository.getVisibilityDistribution(
      scales: const VisibilityScales.uniform(VisibilityScale.coldWater),
    );

    expect(segments.fold<int>(0, (sum, s) => sum + s.count), 1);
  });

  test('percentages sum to 100 across mixed data', () async {
    await seedDive(meters: 6);
    await seedDive(meters: 13);
    await seedDive(bucket: 'good');

    final segments = await repository.getVisibilityDistribution(
      scales: const VisibilityScales.uniform(VisibilityScale.coldWater),
    );

    final total = segments.fold<double>(0, (sum, s) => sum + s.percentage);
    expect(total, closeTo(100, 0.001));
  });

  test('returns nothing when no dive has visibility', () async {
    await seedDive();
    final segments = await repository.getVisibilityDistribution(
      scales: const VisibilityScales.uniform(VisibilityScale.tropical),
    );
    expect(segments, isEmpty);
  });

  test('a range inside one band counts in that band (issue #3226)', () async {
    await seedDive(min: 6, max: 12);
    await seedDive(meters: 7);

    final segments = await repository.getVisibilityDistribution(
      scales: const VisibilityScales.uniform(VisibilityScale.coldWater),
    );

    expect(countsByLabel(segments), {'good': 2});
  });

  test('a range crossing a band edge gets its own segment', () async {
    await seedDive(min: 6, max: 20);
    await seedDive(max: 2);

    final segments = await repository.getVisibilityDistribution(
      scales: const VisibilityScales.uniform(VisibilityScale.tropical),
    );

    expect(countsByLabel(segments), {'poor': 1, 'range_spanning': 1});
    // Bands first, then the spanning segment.
    expect(segments.map((s) => s.label), ['poor', 'range_spanning']);
  });

  test(
    'a dive carrying a measurement and a range counts once, as measured',
    () async {
      await seedDive(meters: 31, min: 2, max: 6);

      final segments = await repository.getVisibilityDistribution(
        scales: const VisibilityScales.uniform(VisibilityScale.tropical),
      );

      expect(countsByLabel(segments), {'excellent': 1});
    },
  );

  // Issue #5212: each dive bins on the scale for its water type, its own or
  // its site's; a dive with neither (or an empty one) bins on salt's.
  group('a scale per water type', () {
    const scales = VisibilityScales(
      salt: VisibilityScale.tropical,
      fresh: VisibilityScale.coldWater,
      brackish: VisibilityScale.temperate,
    );

    test('10 m is good in fresh water and moderate in salt', () async {
      await seedDive(meters: 10, waterType: 'fresh');
      await seedDive(meters: 10, waterType: 'salt');
      final segments = await repository.getVisibilityDistribution(
        scales: scales,
      );
      expect(countsByLabel(segments), {'good': 1, 'moderate': 1});
    });

    test('an empty or missing water type reads as salt', () async {
      await seedDive(meters: 10, waterType: '');
      await seedDive(meters: 10);
      final segments = await repository.getVisibilityDistribution(
        scales: scales,
      );
      expect(countsByLabel(segments), {'moderate': 2});
    });

    test("a dive with no water type of its own takes its site's", () async {
      await seedSite('lake', 'fresh');
      await seedDive(meters: 10, siteId: 'lake');
      final segments = await repository.getVisibilityDistribution(
        scales: scales,
      );
      expect(countsByLabel(segments), {'good': 1});
    });

    test('a fresh range that is one fresh band is not spanning', () async {
      await seedDive(min: 6, max: 12, waterType: 'fresh');
      final segments = await repository.getVisibilityDistribution(
        scales: scales,
      );
      expect(countsByLabel(segments), {'good': 1});
    });

    test('brackish dives use the brackish scale', () async {
      // Temperate: good from 10 m.
      await seedDive(meters: 10, waterType: 'brackish');
      final segments = await repository.getVisibilityDistribution(
        scales: scales,
      );
      expect(countsByLabel(segments), {'good': 1});
    });

    test('the drill-down returns the dives the chart counted', () async {
      await seedSite('lake', 'fresh');
      await seedDive(meters: 10, siteId: 'lake');
      final lakeDive = 'dive-$seq';
      await seedDive(meters: 10, waterType: 'salt');
      final ids = await repository.getVisibilityDiveIds(
        scales: scales,
        bucket: 'good',
      );
      expect(ids, [lakeDive]);
    });
  });

  test('an unrecognised water type falls through to the site, as the dive '
      'page reads it (issue #5212)', () async {
    const scales = VisibilityScales(
      salt: VisibilityScale.tropical,
      fresh: VisibilityScale.coldWater,
      brackish: VisibilityScale.temperate,
    );
    await seedSite('lake2', 'fresh');
    await seedDive(meters: 10, waterType: 'kelp', siteId: 'lake2');
    final segments = await repository.getVisibilityDistribution(scales: scales);
    expect(countsByLabel(segments), {'good': 1});
  });
}
