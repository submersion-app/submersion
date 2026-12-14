import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';

void main() {
  test('a reckoned path becomes WGS84 points from its start, with times', () {
    const start = GeoPoint(47.25, 8.66);
    final lake = lakePathOf(
      id: 'dive-1',
      start: start,
      active: true,
      path: ReckonedPath(
        points: const [
          ReckonedPoint(east: 0, north: 0, depth: 0, timeSeconds: 0),
          ReckonedPoint(east: 100, north: 0, depth: 12, timeSeconds: 300),
          ReckonedPoint(east: 100, north: -50, depth: 20, timeSeconds: 900),
        ],
        provenance: PathProvenance.deadReckoned,
        minEast: 0,
        maxEast: 100,
        minNorth: -50,
        maxNorth: 0,
        maxDepth: 20,
        durationSeconds: 900,
      ),
    );
    expect(lake.id, 'dive-1');
    expect(lake.active, isTrue);
    expect(lake.timesSeconds, [0, 300, 900]);
    expect(lake.points.first.latitude, start.latitude);
    expect(lake.points.first.longitude, start.longitude);
    expect(lake.points[1].depthMeters, 12);
    // Back to metres: the same offsets the path was reckoned in.
    final second = enuOffsetMeters(
      start,
      GeoPoint(lake.points[1].latitude, lake.points[1].longitude),
    );
    expect(second.east, closeTo(100, 0.01));
    expect(second.north, closeTo(0, 0.01));
    final third = enuOffsetMeters(
      start,
      GeoPoint(lake.points[2].latitude, lake.points[2].longitude),
    );
    expect(third.north, closeTo(-50, 0.01));
  });
}
