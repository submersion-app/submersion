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

    test('a line in one piece can carry its dark edge itself', () {
      final line = MapTrackStyle.line<int>(
        points: _points,
        strokeWidth: 4,
        edge: MapTrackEdge.dark,
      );
      expect(line.borderColor, MapTrackColors.casing);
      expect(line.borderStrokeWidth, MapTrackStyle.edgeWidth * 2);
    });

    test('a line in one piece can carry its light edge itself', () {
      final line = MapTrackStyle.line<int>(
        points: _points,
        strokeWidth: 3,
        color: MapTrackColors.driftLine,
        edge: MapTrackEdge.light,
        pattern: const StrokePattern.dotted(),
      );
      expect(line.borderColor, MapTrackColors.halo);
      expect(line.borderStrokeWidth, MapTrackStyle.haloWidth * 2);
    });
  });

  group('MapTrackStyle.underlay', () {
    test('draws each stretch once: the dark edge, with the light edge as its '
        'border', () {
      final underlay = MapTrackStyle.underlay([_points], strokeWidth: 4);
      final edge = underlay.single;
      expect(edge.points, _points);
      expect(edge.color, MapTrackColors.casing);
      expect(edge.strokeWidth, 4 + MapTrackStyle.edgeWidth * 2);
      expect(edge.borderColor, MapTrackColors.halo);
      expect(edge.borderStrokeWidth, MapTrackStyle.haloWidth * 2);
      expect(edge.hitValue, isNull);
    });

    test('gives every stretch the same style, so flutter_map draws all the '
        'light edges before any dark one and both dark edges stay on top '
        'where two stretches cross', () {
      final underlay = MapTrackStyle.underlay([
        _points,
        _other,
      ], strokeWidth: 4);
      expect(underlay, hasLength(2));
      expect(underlay[0].renderHashCode, underlay[1].renderHashCode);
    });

    test('without the dark edge, draws only a light edge by the line', () {
      final underlay = MapTrackStyle.underlay(
        [_points],
        strokeWidth: 2,
        darkEdge: false,
      );
      expect(underlay.single.color, MapTrackColors.halo);
      expect(underlay.single.strokeWidth, 2 + MapTrackStyle.haloWidth * 2);
      expect(underlay.single.borderStrokeWidth, 0);
    });

    test('is solid by default and follows the pattern of a dashed line, so '
        'its edge leaves the dashes\' gaps open', () {
      expect(
        MapTrackStyle.underlay([_points], strokeWidth: 3).single.pattern,
        const StrokePattern.solid(),
      );
      final dashed = StrokePattern.dashed(segments: [10, 6]);
      for (final darkEdge in [true, false]) {
        final edge = MapTrackStyle.underlay(
          [_points],
          strokeWidth: 3,
          darkEdge: darkEdge,
          pattern: dashed,
        ).single;
        expect(edge.pattern, dashed);
      }
    });

    test('skips an empty stretch', () {
      final underlay = MapTrackStyle.underlay([
        const <LatLng>[],
        _points,
      ], strokeWidth: 3);
      expect(underlay.single.points, _points);
    });

    test('draws nothing for no stretches', () {
      expect(MapTrackStyle.underlay(const [], strokeWidth: 3), isEmpty);
    });
  });
}
