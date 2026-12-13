import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track_point.dart';
import 'package:submersion/features/nav_track/domain/nav_track_corrector.dart';
import 'package:submersion/features/nav_track/domain/nav_track_exit_fix_fit.dart';
import 'package:submersion/features/nav_track/domain/nav_track_georef.dart';

const _origin = GeoPoint(28.4374, 34.4591);

/// A dive's true path, as (east, north) metres from [_origin], recorded
/// the way a dead-reckoned route drifts: every point rotated
/// [recordedRotationDeg] clockwise about the origin and multiplied by
/// [recordedScale].
List<NavTrackPoint> _recorded(
  List<({double east, double north})> truePath, {
  required double recordedRotationDeg,
  required double recordedScale,
}) {
  final theta = recordedRotationDeg * math.pi / 180;
  final cosT = math.cos(theta);
  final sinT = math.sin(theta);
  return [
    for (var i = 0; i < truePath.length; i++)
      NavTrackPoint(
        timestamp: 1000 + i,
        east:
            (truePath[i].east * cosT + truePath[i].north * sinT) *
            recordedScale,
        north:
            (truePath[i].north * cosT - truePath[i].east * sinT) *
            recordedScale,
        depth: 10,
      ),
  ];
}

/// [steps] + 1 evenly spaced points from [from] to [to], both included.
List<({double east, double north})> _line(
  ({double east, double north}) from,
  ({double east, double north}) to, {
  int steps = 20,
}) => [
  for (var i = 0; i <= steps; i++)
    (
      east: from.east + (to.east - from.east) * i / steps,
      north: from.north + (to.north - from.north) * i / steps,
    ),
];

GeoPoint _at(double east, double north) =>
    offsetToGeoPoint(_origin, east: east, north: north);

void main() {
  group('NavTrackExitFixFit.fit', () {
    test('undoes a rotated and shrunk route so it ends at the exit fix', () {
      // Out 200 m east along the reef, then 120 m north to the exit.
      final truePath = [
        ..._line((east: 0, north: 0), (east: 200, north: 0)),
        ..._line((east: 200, north: 0), (east: 200, north: 120)).skip(1),
      ];
      final points = _recorded(
        truePath,
        recordedRotationDeg: -35,
        recordedScale: 0.4,
      );

      final fit = NavTrackExitFixFit.fit(
        points,
        origin: _origin,
        exitFix: _at(200, 120),
      );

      expect(fit, isNotNull);
      expect(fit!.headingOffsetDeg, closeTo(35, 0.01));
      expect(fit.scaleFactor, closeTo(2.5, 0.001));

      final corrected = NavTrackCorrector.apply(
        points,
        NavTrackCorrection(
          headingOffsetDeg: fit.headingOffsetDeg,
          scaleFactor: fit.scaleFactor,
        ),
      );
      // The whole shape comes back, not only the end: the turn point too.
      final turn = corrected[20];
      expect(turn.east, closeTo(200, 0.5));
      expect(turn.north, closeTo(0, 0.5));
      expect(corrected.last.east, closeTo(200, 0.5));
      expect(corrected.last.north, closeTo(120, 0.5));
    });

    test('lands the end exactly when the route does not start at 0, 0', () {
      final truePath = _line((east: 6, north: -4), (east: -150, north: 90));
      final points = _recorded(
        truePath,
        recordedRotationDeg: 50,
        recordedScale: 1.8,
      );

      final fit = NavTrackExitFixFit.fit(
        points,
        origin: _origin,
        exitFix: _at(-150, 90),
      );

      expect(fit, isNotNull);
      final corrected = NavTrackCorrector.apply(
        points,
        NavTrackCorrection(
          headingOffsetDeg: fit!.headingOffsetDeg,
          scaleFactor: fit.scaleFactor,
        ),
      );
      expect(corrected.last.east, closeTo(-150, 0.5));
      expect(corrected.last.north, closeTo(90, 0.5));
    });

    test('reports the rotation within the alignment page range', () {
      final truePath = _line((east: 0, north: 0), (east: 0, north: 150));
      final points = _recorded(
        truePath,
        recordedRotationDeg: 160,
        recordedScale: 1,
      );

      final fit = NavTrackExitFixFit.fit(
        points,
        origin: _origin,
        exitFix: _at(0, 150),
      );

      expect(fit!.headingOffsetDeg, closeTo(-160, 0.01));
      expect(fit.scaleFactor, closeTo(1, 0.001));
    });

    test('leaves a dive that ends near its entry alone', () {
      // Out and back: the exit is 15 m from the entry, too close to tell
      // a rotation from GPS scatter.
      final truePath = [
        ..._line((east: 0, north: 0), (east: 200, north: 0)),
        ..._line((east: 200, north: 0), (east: 15, north: 0)).skip(1),
      ];
      final points = _recorded(
        truePath,
        recordedRotationDeg: -35,
        recordedScale: 0.4,
      );

      expect(
        NavTrackExitFixFit.fit(points, origin: _origin, exitFix: _at(15, 0)),
        isNull,
      );
    });

    test('leaves a route whose recorded end is near its start alone', () {
      final truePath = _line((east: 0, north: 0), (east: 100, north: 0));
      // Shrunk so far that the recorded end sits 20 m from its start.
      final points = _recorded(
        truePath,
        recordedRotationDeg: 0,
        recordedScale: 0.2,
      );

      expect(
        NavTrackExitFixFit.fit(points, origin: _origin, exitFix: _at(100, 0)),
        isNull,
      );
    });

    test('leaves a fit outside the scale range alone', () {
      final truePath = _line((east: 0, north: 0), (east: 100, north: 0));
      final points = _recorded(
        truePath,
        recordedRotationDeg: 0,
        recordedScale: 1,
      );

      // An exit fix 2 km away would need a 20x scale: a bad fix, not drift.
      expect(
        NavTrackExitFixFit.fit(points, origin: _origin, exitFix: _at(2000, 0)),
        isNull,
      );
    });

    test('leaves a route that starts farther out than the exit fix alone', () {
      // The first sample sits 60 m from the origin and the exit fix only
      // 45 m: two sizes put the end at that distance, and nothing says
      // which one is the drift.
      final truePath = _line((east: 60, north: 0), (east: 0, north: 45));
      final points = _recorded(
        truePath,
        recordedRotationDeg: 0,
        recordedScale: 1,
      );

      expect(
        NavTrackExitFixFit.fit(points, origin: _origin, exitFix: _at(0, 45)),
        isNull,
      );
    });

    test('fits only the dive, not a trailing GPS-fix run', () {
      // A recording that ends with the console re-placing itself on a GPS
      // fix: a 300 m jump the corrector leaves out of its active range.
      final truePath = _line((east: 0, north: 0), (east: 200, north: 0));
      final dive = _recorded(
        truePath,
        recordedRotationDeg: -35,
        recordedScale: 0.4,
      );
      // The diver surfaces at the recorded end, then the fix arrives.
      final surfaced = NavTrackPoint(
        timestamp: dive.last.timestamp + 1,
        east: dive.last.east,
        north: dive.last.north,
        depth: 0,
      );
      final points = [
        ...dive,
        surfaced,
        for (var i = 0; i < 5; i++)
          NavTrackPoint(
            timestamp: surfaced.timestamp + 1 + i,
            east: 300,
            north: 300,
            depth: 0,
          ),
      ];
      final range = NavTrackCorrector.activeRange(points);
      expect(range.end, dive.length);

      final fit = NavTrackExitFixFit.fit(
        points,
        origin: _origin,
        exitFix: _at(200, 0),
      );

      expect(fit!.headingOffsetDeg, closeTo(35, 0.01));
      expect(fit.scaleFactor, closeTo(2.5, 0.001));
    });
  });
}
