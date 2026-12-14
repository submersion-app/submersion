import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track_point.dart';
import 'package:submersion/features/nav_track/domain/nav_track_georef.dart';
import 'package:submersion/features/nav_track/domain/seacraft_enc_anchor.dart';

/// A calm swim: one sample every second, starting 100 m north and 50 m east
/// of the console's origin, moving 1 m east per second at 5 m.
List<NavTrackPoint> _swim({int start = 1000, int count = 60}) => [
  for (var i = 0; i < count; i++)
    NavTrackPoint(
      timestamp: start + i,
      north: 100,
      east: 50.0 + i,
      depth: i == 0 ? 0 : 5,
    ),
];

void main() {
  const origin = GeoPoint(10, 20);

  test('places the start from a fix taken during the recording', () {
    final points = _swim();
    // The true start sits 100 m north, 50 m east of origin. A fix at
    // sample 10 is 10 m further east.
    final trueStart = offsetToGeoPoint(origin, east: 50, north: 100);
    final fixAt10 = offsetToGeoPoint(trueStart, east: 10, north: 0);

    final anchor = seacraftEncAnchor(
      points: points,
      fixes: [(timestamp: 1010, position: fixAt10)],
    );

    expect(anchor!.source, SeacraftEncAnchorSource.gpsFix);
    expect(distanceMeters(anchor.position, trueStart), lessThan(0.01));
  });

  test('takes the median of several fixes', () {
    final points = _swim();
    final trueStart = offsetToGeoPoint(origin, east: 50, north: 100);
    final off = offsetToGeoPoint(trueStart, east: 500, north: 0);

    final anchor = seacraftEncAnchor(
      points: points,
      fixes: [
        (
          timestamp: 1005,
          position: offsetToGeoPoint(trueStart, east: 5, north: 0),
        ),
        (
          timestamp: 1020,
          position: offsetToGeoPoint(trueStart, east: 20, north: 0),
        ),
        (timestamp: 1030, position: off),
      ],
    );

    expect(distanceMeters(anchor!.position, trueStart), lessThan(0.5));
  });

  test('keeps a route whose fixes straddle the antimeridian in place', () {
    final points = _swim();
    // The start sits half a metre west of 180 degrees. Two fixes, each a
    // metre off (one east, one west), put the start on both sides of it.
    const trueStart = GeoPoint(-17, 180 - 0.5 / 111320 / 0.9563);
    GeoPoint fixAt(int second, double error) {
      final p = offsetToGeoPoint(
        trueStart,
        east: (second - 1000) + error,
        north: 0,
      );
      return GeoPoint(p.latitude, normalizeLongitude(p.longitude));
    }

    final anchor = seacraftEncAnchor(
      points: points,
      fixes: [
        (timestamp: 1005, position: fixAt(1005, 1)),
        (timestamp: 1020, position: fixAt(1020, -1)),
      ],
    );

    expect(distanceMeters(anchor!.position, trueStart), lessThan(1.5));
    expect(anchor.position.longitude, inInclusiveRange(-180, 180));
  });

  test('ignores fixes that match no sample', () {
    final anchor = seacraftEncAnchor(
      points: _swim(),
      fixes: [(timestamp: 900, position: const GeoPoint(1, 1))],
    );
    expect(anchor, isNull);
  });

  test('falls back to the plan origin moved to the start', () {
    final anchor = seacraftEncAnchor(
      points: _swim(),
      fixes: const [],
      planOrigin: origin,
    );
    expect(anchor!.source, SeacraftEncAnchorSource.planOrigin);
    expect(
      distanceMeters(
        anchor.position,
        offsetToGeoPoint(origin, east: 50, north: 100),
      ),
      lessThan(0.01),
    );
  });

  test('keeps the plan origin when the last fix before agrees', () {
    final start = offsetToGeoPoint(origin, east: 50, north: 100);
    final anchor = seacraftEncAnchor(
      points: _swim(),
      fixes: [
        (
          timestamp: 1000 - 600,
          position: offsetToGeoPoint(start, east: 40, north: 0),
        ),
      ],
      planOrigin: origin,
    );
    expect(anchor!.source, SeacraftEncAnchorSource.planOrigin);
  });

  test('drops the plan origin when the last fix before is far off', () {
    final start = offsetToGeoPoint(origin, east: 50, north: 100);
    final anchor = seacraftEncAnchor(
      points: _swim(),
      fixes: [
        // An older fix that agrees, then the latest one far away.
        (timestamp: 1000 - 900, position: start),
        (
          timestamp: 1000 - 60,
          position: offsetToGeoPoint(start, east: 0, north: 2000),
        ),
      ],
      planOrigin: origin,
    );
    expect(anchor, isNull);
  });

  test('ignores a far fix taken long before the recording', () {
    final start = offsetToGeoPoint(origin, east: 50, north: 100);
    final anchor = seacraftEncAnchor(
      points: _swim(),
      fixes: [
        (
          timestamp: 1000 - 3600,
          position: offsetToGeoPoint(start, east: 0, north: 2000),
        ),
      ],
      planOrigin: origin,
    );
    expect(anchor!.source, SeacraftEncAnchorSource.planOrigin);
  });

  test('has nothing to offer without fixes or a plan', () {
    expect(seacraftEncAnchor(points: _swim(), fixes: const []), isNull);
    expect(seacraftEncAnchor(points: const [], fixes: const []), isNull);
  });
}
