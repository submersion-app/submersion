import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';

const _points = [LatLng(27.0, 33.9), LatLng(27.01, 33.91)];

void main() {
  group('MapTrackStyle.line', () {
    test('defaults to the track colour with a dark edge on each side', () {
      final line = MapTrackStyle.line<int>(points: _points, strokeWidth: 4);
      expect(line.color, MapTrackColors.track);
      expect(line.strokeWidth, 4);
      expect(line.borderColor, MapTrackColors.casing);
      // flutter_map widens the border stroke by borderStrokeWidth in total.
      expect(line.borderStrokeWidth, MapTrackStyle.edgeWidth * 2);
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

    test('drops the edge when not cased', () {
      final line = MapTrackStyle.line<int>(
        points: _points,
        strokeWidth: 2,
        cased: false,
      );
      expect(line.borderStrokeWidth, 0);
    });
  });

  group('MapTrackStyle.casings', () {
    test(
      'draws one casing line per piece, wider than the line by the edge',
      () {
        final casings = MapTrackStyle.casings([
          _points,
          const [LatLng(27.01, 33.91), LatLng(27.02, 33.92)],
        ], strokeWidth: 4);
        expect(casings, hasLength(2));
        for (final c in casings) {
          expect(c.color, MapTrackColors.casing);
          expect(c.strokeWidth, 4 + MapTrackStyle.edgeWidth * 2);
          expect(c.borderStrokeWidth, 0);
          expect(c.hitValue, isNull);
        }
      },
    );

    test('casings share one render hash, so flutter_map draws them as one '
        'path without notches between pieces', () {
      final casings = MapTrackStyle.casings([
        _points,
        const [LatLng(27.01, 33.91), LatLng(27.02, 33.92)],
      ], strokeWidth: 4);
      expect(casings[0].renderHashCode, casings[1].renderHashCode);
    });

    test('skips an empty piece', () {
      final casings = MapTrackStyle.casings([
        const <LatLng>[],
        _points,
      ], strokeWidth: 3);
      expect(casings, hasLength(1));
    });
  });
}
