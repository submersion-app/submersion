import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_texture.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh.dart';

const _n = 9;
const _level = 400.0;

/// Red channel of the centre texel of a plane tilted by [east] and [north]
/// metres per pixel, all of it below the water surface.
int _shadeOf({required double east, required double north}) {
  final heights = Float32List(_n * _n);
  for (var y = 0; y < _n; y++) {
    for (var x = 0; x < _n; x++) {
      // Row 0 is the north edge, as in a map tile.
      heights[y * _n + x] = _level - 50 + east * x - north * y;
    }
  }
  final job = TileMeshJob(
    rgba: Uint8List(_n * _n * 4),
    size: _n,
    groundSize: _n.toDouble(), // one metre per pixel
    resolution: 4,
    waterLevel: _level,
    exaggeration: 1,
    zoom: 17,
  );
  final texture = bakeTerrainTexture(heights, _n, job);
  const centre = (_n ~/ 2) * _n + _n ~/ 2;
  return texture[centre * 4];
}

void main() {
  test('the baked hillshade is lit from the north-west, as the material', () {
    // Ground falling away to the north-west (rising east and south) faces
    // the light; ground falling away to the south-east turns from it.
    final facingNorthWest = _shadeOf(east: 0.5, north: -0.5);
    final facingNorthEast = _shadeOf(east: -0.5, north: -0.5);
    final facingSouthEast = _shadeOf(east: -0.5, north: 0.5);
    expect(facingNorthWest, greaterThan(facingNorthEast));
    expect(facingNorthEast, greaterThan(facingSouthEast));
  });
}
