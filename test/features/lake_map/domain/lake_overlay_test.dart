import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_terrain_look.dart';

void main() {
  group('LakeTerrainLook.from', () {
    test('automatic contours keep the lake spacing, in feet too', () {
      const appearance = SeascapeAppearance();
      final metres = LakeTerrainLook.from(
        appearance,
        contours: true,
        walls: false,
        feet: false,
      );
      expect(metres.contourMajorMeters, 25);
      expect(metres.contourMinorMeters, 5);
      expect(metres.levels, isEmpty);
      expect(metres.wallAngleDeg, 0, reason: 'walls switched off');
      expect(metres.rampMaxMeters, 0, reason: 'the baked ramp');

      final feet = LakeTerrainLook.from(
        appearance,
        contours: true,
        walls: false,
        feet: true,
      );
      expect(feet.contourMajorMeters, closeTo(30.48, 1e-9));
      expect(feet.contourMinorMeters, closeTo(6.096, 1e-9));
    });

    test('custom levels replace the automatic ones, shallowest first', () {
      final appearance = SeascapeAppearance(
        contourMode: SeascapeContourMode.custom,
        customLevels: [
          for (var d = 10; d >= 1; d--)
            SeascapeContourLevel(depthMeters: d * 3.0, colorArgb: d),
        ],
      );
      final look = LakeTerrainLook.from(
        appearance,
        contours: true,
        walls: true,
        feet: false,
      );
      expect(look.contourMajorMeters, 0);
      expect(look.contourMinorMeters, 0);
      expect(look.levels.length, LakeTerrainLook.maxLevels);
      expect(look.levels.first, (depthMeters: 3.0, colorArgb: 1));
      expect(look.wallAngleDeg, appearance.wallAngleDeg);
    });

    test('a banded ramp without a range bands the whole ramp', () {
      final look = LakeTerrainLook.from(
        const SeascapeAppearance(rampBanded: true),
        contours: false,
        walls: false,
        feet: false,
      );
      expect(look.rampBands, LakeTerrainLook.bandCount);
      expect(look.rampMaxMeters, 250);
      expect(look.contours, isFalse);

      final ranged = LakeTerrainLook.from(
        const SeascapeAppearance(rampMaxDepthMeters: 40),
        contours: true,
        walls: false,
        feet: false,
      );
      expect(ranged.rampMaxMeters, 40);
      expect(ranged.legendDeepestMeters, 40);
      expect(ranged.rampBands, 0);
    });

    test('takes the surface mode of the appearance', () {
      for (final mode in SeascapeSurfaceMode.values) {
        final look = LakeTerrainLook.from(
          SeascapeAppearance(surfaceMode: mode),
          contours: true,
          walls: false,
          feet: false,
        );
        expect(look.surface, mode);
        expect(look.wantsImagery, mode != SeascapeSurfaceMode.depth);
      }
      expect(
        const LakeTerrainLook(),
        isNot(const LakeTerrainLook(surface: SeascapeSurfaceMode.imagery)),
        reason: 'a surface change restyles the tiles',
      );
    });
  });

  group('LakeOverlayPath.pointAt', () {
    const points = [
      LakeOverlayPoint(longitude: 9.0, latitude: 47.0),
      LakeOverlayPoint(longitude: 9.1, latitude: 47.0, depthMeters: 20),
      LakeOverlayPoint(longitude: 9.1, latitude: 47.1, depthMeters: 10),
    ];

    test('interpolates along the timeline', () {
      const path = LakeOverlayPath(
        id: 'd',
        points: points,
        timesSeconds: [0, 100, 300],
      );
      expect(path.pointAt(0), points.first);
      expect(path.pointAt(1), points.last);
      final mid = path.pointAt(0.5)!; // 150 s: a quarter of the second leg
      expect(mid.longitude, closeTo(9.1, 1e-9));
      expect(mid.latitude, closeTo(47.025, 1e-9));
      expect(mid.depthMeters, closeTo(17.5, 1e-9));
    });

    test('has no point without a matching timeline', () {
      expect(
        const LakeOverlayPath(id: 'd', points: points).pointAt(0.5),
        isNull,
      );
      expect(
        const LakeOverlayPath(
          id: 'd',
          points: points,
          timesSeconds: [0, 1],
        ).pointAt(0.5),
        isNull,
      );
    });
  });
}
