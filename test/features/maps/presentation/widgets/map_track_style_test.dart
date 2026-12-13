import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';

const _points = [LatLng(27.0, 33.9), LatLng(27.01, 33.91)];
const _other = [LatLng(27.01, 33.91), LatLng(27.02, 33.92)];

void main() {
  group('MapTrackStyle.line', () {
    test('defaults to the track colour, round, with no edge of its own', () {
      final line = MapTrackStyle.line<int>(points: _points, strokeWidth: 4);
      expect(line.color, MapTrackColors.track);
      expect(line.strokeWidth, 4);
      // The edges live in the underlay layer, never on the line.
      expect(line.borderStrokeWidth, 0);
      expect(line.strokeCap, StrokeCap.round);
      expect(line.strokeJoin, StrokeJoin.round);
    });

    test('keeps the given colour, hit value and pattern', () {
      const pattern = StrokePattern.dotted();
      final line = MapTrackStyle.line<String>(
        points: _points,
        strokeWidth: 3,
        color: MapTrackColors.driftLine,
        hitValue: 'a',
        pattern: pattern,
      );
      expect(line.color, MapTrackColors.driftLine);
      expect(line.hitValue, 'a');
      expect(line.pattern, pattern);
      expect(line.points, _points);
    });
  });

  group('MapTrackStyle.underlay', () {
    test('draws a light edge, then a dark edge, along each stretch', () {
      final underlay = MapTrackStyle.underlay([_points], strokeWidth: 4);
      expect(underlay, hasLength(2));

      final [halo, casing] = underlay;
      expect(halo.color, MapTrackColors.halo);
      expect(
        halo.strokeWidth,
        4 + MapTrackStyle.edgeWidth * 2 + MapTrackStyle.haloWidth * 2,
      );
      expect(casing.color, MapTrackColors.casing);
      expect(casing.strokeWidth, 4 + MapTrackStyle.edgeWidth * 2);
      for (final edge in underlay) {
        expect(edge.points, _points);
        expect(edge.hitValue, isNull);
        expect(edge.borderStrokeWidth, 0);
      }
    });

    test('puts every light edge below every dark edge, so where two '
        'stretches cross, both dark edges stay on top', () {
      final underlay = MapTrackStyle.underlay([
        _points,
        _other,
      ], strokeWidth: 4);
      expect(underlay.map((p) => p.color), [
        MapTrackColors.halo,
        MapTrackColors.halo,
        MapTrackColors.casing,
        MapTrackColors.casing,
      ]);
    });

    test('without the dark edge, draws only a light edge by the line', () {
      final underlay = MapTrackStyle.underlay(
        [_points],
        strokeWidth: 2,
        darkEdge: false,
      );
      expect(underlay, hasLength(1));
      expect(underlay.single.color, MapTrackColors.halo);
      expect(underlay.single.strokeWidth, 2 + MapTrackStyle.haloWidth * 2);
    });

    test('skips an empty stretch', () {
      final underlay = MapTrackStyle.underlay([
        const <LatLng>[],
        _points,
      ], strokeWidth: 3);
      expect(underlay, hasLength(2));
      expect(underlay.every((p) => p.points == _points), isTrue);
    });

    test('draws nothing for no stretches', () {
      expect(MapTrackStyle.underlay(const [], strokeWidth: 3), isEmpty);
    });
  });
}
