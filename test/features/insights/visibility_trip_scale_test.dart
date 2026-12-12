import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/effective_visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

import '../../helpers/test_database.dart';

/// Insights band each dive on its trip's visibility scale (issue #5543):
/// the trip's own, else its valid parent's, else the diver's scale for the
/// dive's water type, as the Dart resolver reads it.
void main() {
  late AppDatabase db;
  late InsightsRepository repository;

  // The diver dives at home in cold water.
  const diver = VisibilityScales(
    salt: VisibilityScale.coldWater,
    fresh: VisibilityScale.temperate,
    brackish: VisibilityScale.coldWater,
  );

  setUp(() async {
    db = await setUpTestDatabase();
    repository = InsightsRepository();
  });

  tearDown(() {
    DatabaseService.instance.resetForTesting();
  });

  Future<void> seedTrip(
    String id, {
    String? parent,
    String? scale,
    double? excellent,
    double? good,
    double? moderate,
  }) => db.customStatement(
    'INSERT INTO trips (id, name, start_date, end_date, parent_trip_id, '
    'visibility_scale, visibility_excellent_m, visibility_good_m, '
    'visibility_moderate_m, created_at, updated_at) '
    'VALUES (?, ?, 0, 0, ?, ?, ?, ?, ?, 0, 0)',
    [id, id, parent, scale, excellent, good, moderate],
  );

  var seq = 0;
  Future<String> seedDive({
    double? meters,
    double? min,
    double? max,
    String? tripId,
    String? waterType,
  }) async {
    seq++;
    final id = 'dive-$seq';
    await db.customStatement(
      'INSERT INTO dives (id, dive_date_time, visibility_meters, '
      'visibility_min_meters, visibility_max_meters, trip_id, water_type, '
      'created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, 0, 0)',
      [
        id,
        DateTime.utc(2026, 1, 1).millisecondsSinceEpoch + seq,
        meters,
        min,
        max,
        tripId,
        waterType,
      ],
    );
    return id;
  }

  Future<Map<String, String?>> keys() async {
    final rows = await repository.getFocusFactorRows(visibilityScales: diver);
    return {for (final r in rows) r.diveId: r.visibilityKey};
  }

  Future<List<String>> bucket(String key) =>
      repository.getVisibilityDiveIds(scales: diver, bucket: key);

  test(
    'a dive on a trip reads the trip scale; off-trip the diver\'s',
    () async {
      await seedTrip('red', scale: 'tropical');
      final onTrip = await seedDive(meters: 20, tripId: 'red');
      final home = await seedDive(meters: 20);
      final k = await keys();
      expect(k[onTrip], 'good');
      expect(k[home], 'excellent');
      expect(await bucket('good'), [onTrip]);
      expect(await bucket('excellent'), [home]);
    },
  );

  test('ranges read on the trip scale', () async {
    await seedTrip('red', scale: 'tropical');
    final inside = await seedDive(min: 6, max: 12, tripId: 'red');
    final spanning = await seedDive(min: 4, max: 12, tripId: 'red');
    final k = await keys();
    expect(k[inside], 'moderate');
    expect(k[spanning], visibilityRangeSpanningKey);
  });

  test('a trip scale replaces a fresh dive\'s water-type scale', () async {
    await seedTrip('springs', scale: 'tropical');
    final dive = await seedDive(
      meters: 20,
      tripId: 'springs',
      waterType: 'fresh',
    );
    expect((await keys())[dive], 'good');
  });

  test('custom trip thresholds band the dive', () async {
    await seedTrip(
      'sound',
      scale: 'custom',
      excellent: 8,
      good: 4,
      moderate: 1.5,
    );
    final dive = await seedDive(meters: 9, tripId: 'sound');
    expect((await keys())[dive], 'excellent');
  });

  test('a broken custom trip falls through to the diver', () async {
    await seedTrip('half', scale: 'custom', excellent: 8, moderate: 1.5);
    await seedTrip(
      'upside',
      scale: 'custom',
      excellent: 4,
      good: 8,
      moderate: 1.5,
    );
    final half = await seedDive(meters: 7, tripId: 'half');
    final upside = await seedDive(meters: 7, tripId: 'upside');
    final k = await keys();
    expect(k[half], 'good');
    expect(k[upside], 'good');
  });

  test('a side trip inherits; its own scale wins', () async {
    await seedTrip('red', scale: 'tropical');
    await seedTrip('dahab', parent: 'red');
    await seedTrip('lake', parent: 'red', scale: 'coldWater');
    final inherits = await seedDive(meters: 20, tripId: 'dahab');
    final own = await seedDive(meters: 20, tripId: 'lake');
    final k = await keys();
    expect(k[inherits], 'good');
    expect(k[own], 'excellent');
  });

  test('an invalid parent link lends nothing', () async {
    await seedTrip('top', scale: 'tropical');
    await seedTrip('middle', parent: 'top', scale: 'temperate');
    await seedTrip('deep', parent: 'middle');
    await seedTrip('orphan', parent: 'gone');
    final deep = await seedDive(meters: 20, tripId: 'deep');
    final orphan = await seedDive(meters: 20, tripId: 'orphan');
    final k = await keys();
    expect(k[deep], 'excellent');
    expect(k[orphan], 'excellent');
  });

  test('SQL agrees with the Dart resolver', () async {
    const trips = <String?, VisibilityScale?>{
      null: null,
      'tropical': VisibilityScale.tropical,
      'temperate': VisibilityScale.temperate,
      'coldWater': VisibilityScale.coldWater,
    };
    for (final name in trips.keys) {
      if (name != null) await seedTrip(name, scale: name);
    }
    const values = [0.5, 2.0, 4.0, 6.0, 9.0, 12.0, 15.0, 22.0, 31.0];
    final expected = <String, String>{};
    for (final MapEntry(key: trip, value: tripScale) in trips.entries) {
      for (final water in [null, 'fresh', 'salt']) {
        final scale = effectiveVisibilityScale(
          diverScales: diver,
          waterType: water == null ? null : WaterType.values.byName(water),
          tripScale: tripScale,
        );
        for (final m in values) {
          final id = await seedDive(meters: m, tripId: trip, waterType: water);
          expected[id] = scale.bandFor(m).name;
        }
        for (var i = 0; i < values.length - 1; i++) {
          final range = VisibilityRange(minM: values[i], maxM: values[i + 1]);
          final id = await seedDive(
            min: range.minM,
            max: range.maxM,
            tripId: trip,
            waterType: water,
          );
          expected[id] =
              scale.bandForRange(range)?.name ?? visibilityRangeSpanningKey;
        }
      }
    }
    final k = await keys();
    for (final MapEntry(key: id, value: band) in expected.entries) {
      expect(k[id], band, reason: id);
    }
  });
}
