import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/ground_height.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

TileHeightGrid grid(List<double> heights, int size) =>
    (heights: Float32List.fromList(heights), size: size);

void main() {
  group('heightOnGrid', () {
    test('follows the triangles, not the nearest vertex', () {
      // One cell rising 100 m to the east.
      final slope = grid([0, 100, 0, 100], 2);
      expect(heightOnGrid(slope, 0.4, 0.2), closeTo(40, 1e-6));
      expect(heightOnGrid(slope, 0.8, 0.9), closeTo(80, 1e-6));
      expect(heightOnGrid(slope, 1, 1), 100);
    });

    test('splits a cell along the mesh diagonal', () {
      // Only the south-east corner is high: the north-west triangle is flat.
      final corner = grid([0, 0, 0, 100], 2);
      expect(heightOnGrid(corner, 0.4, 0.4), closeTo(0, 1e-6));
      expect(heightOnGrid(corner, 0.75, 0.75), closeTo(50, 1e-6));
    });

    test('is null where a triangle has a corner without data', () {
      final hole = grid([double.nan, 10, 10, 10], 2);
      expect(heightOnGrid(hole, 0.2, 0.2), isNull);
      expect(heightOnGrid(hole, 0.8, 0.8), closeTo(10, 1e-6));
    });
  });

  group('drawnGroundAt', () {
    final frame = LocalFrame(8.3, 47.0);
    final (coarse, _, _) = frame.tileAt(10, 10, 10);
    final (fine, _, _) = frame.tileAt(10, 10, 11);
    final high = grid([50, 50, 50, 50], 2);
    final low = grid([-80, -80, -80, -80], 2);
    final none = grid(List.filled(4, double.nan), 2);

    double? at(Map<TileId, TileHeightGrid> drawn) => drawnGroundAt(
      frame: frame,
      x: 10,
      z: 10,
      minZoom: 10,
      maxZoom: 13,
      drawnGrid: (id) => drawn[id],
    );

    test('takes the coarse tile while that is the one on screen', () {
      expect(at({coarse: high}), 50);
    });

    test('takes the fine tile once it is on screen', () {
      expect(at({fine: low}), -80);
    });

    test('goes on to other drawn terrain past a sample without data', () {
      expect(at({fine: none, coarse: high}), 50);
    });

    test('is null where nothing is drawn', () {
      expect(at({}), isNull);
    });
  });
}
