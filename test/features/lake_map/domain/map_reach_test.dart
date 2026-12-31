import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/map_reach.dart';

void main() {
  const view = MapReach(
    latitude: 47,
    longitude: 9,
    halfHeight: 0.5,
    halfWidth: 1,
  );

  LakeBbox box(double west, double south, double east, double north) =>
      LakeBbox(west: west, south: south, east: east, north: north);

  test('touches a box inside it, around it or over its edge', () {
    expect(view.touches(box(8.9, 46.9, 9.1, 47.1)), isTrue);
    expect(view.touches(box(0, 40, 20, 50)), isTrue);
    expect(view.touches(box(9.9, 47.4, 11, 48)), isTrue);
  });

  test('does not touch a box beside it, either way', () {
    expect(view.touches(box(10.1, 46.9, 10.5, 47.1)), isFalse);
    expect(view.touches(box(8.9, 47.6, 9.1, 48)), isFalse);
  });

  test('reaches across the date line, however the camera counts', () {
    final fiji = box(-179.9, -18, -179.5, -17);
    for (final longitude in [179.8, -180.2, 539.8]) {
      final here = MapReach(
        latitude: -17.5,
        longitude: longitude,
        halfHeight: 0.5,
        halfWidth: 0.5,
      );
      expect(here.touches(fiji), isTrue, reason: '$longitude');
      expect(here.touches(box(178, -18, 178.5, -17)), isFalse);
    }
  });

  test('covers a view until that leaves it', () {
    final kept = view.scaled(2);
    MapReach at(double longitude) => MapReach(
      latitude: 47,
      longitude: longitude,
      halfHeight: 0.5,
      halfWidth: 1,
    );
    expect(kept.covers(view), isTrue);
    expect(kept.covers(at(9.9)), isTrue);
    expect(kept.covers(at(10.1)), isFalse);
    expect(view.covers(kept), isFalse, reason: 'zoomed out');
  });
}
