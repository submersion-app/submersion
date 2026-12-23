import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

void main() {
  test('children split a tile into four, north-west first', () {
    expect(const TileId(3, 2, 5).children, const [
      TileId(4, 4, 10),
      TileId(4, 5, 10),
      TileId(4, 4, 11),
      TileId(4, 5, 11),
    ]);
  });

  test('a tile at the reference point is found again by its position', () {
    final frame = LocalFrame(8.3, 47.0);
    final (id, u, v) = frame.tileAt(0, 0, 14);
    expect(u, inInclusiveRange(0, 1));
    expect(v, inInclusiveRange(0, 1));
    final (x, z) = frame.tileNorthWest(id);
    final size = frame.tileGroundSize(14);
    // The origin lies inside the tile's footprint (z grows northward).
    expect(x, lessThanOrEqualTo(0));
    expect(x + size, greaterThanOrEqualTo(0));
    expect(z, greaterThanOrEqualTo(0));
    expect(z - size, lessThanOrEqualTo(0));
    final (cx, cz) = frame.tileCenter(id);
    expect(cx, closeTo(x + size / 2, 1e-6));
    expect(cz, closeTo(z - size / 2, 1e-6));
  });

  test('ground size shrinks with latitude and halves per zoom level', () {
    final equator = LocalFrame(0, 0).tileGroundSize(10);
    final alps = LocalFrame(0, 47).tileGroundSize(10);
    expect(alps, lessThan(equator));
    expect(LocalFrame(0, 47).tileGroundSize(11), closeTo(alps / 2, 1e-6));
  });

  test('tilesCovering returns every tile of a box once', () {
    final tiles = tilesCovering(8.0, 47.0, 8.5, 47.3, 10);
    expect(tiles.toSet().length, tiles.length);
    expect(tiles, isNotEmpty);
    expect(tiles.every((t) => t.z == 10), isTrue);
    final point = tilesCovering(8.2, 47.1, 8.2, 47.1, 10);
    expect(point, hasLength(1));
  });

  test('tilesCovering stays within the world at its edges', () {
    final world = tilesCovering(-180, -90, 180, 90, 2);
    expect(world, hasLength(16));
    expect(world.every((t) => t.x >= 0 && t.x < 4), isTrue);
    expect(world.every((t) => t.y >= 0 && t.y < 4), isTrue);
  });

  test('toLocal puts the reference point at the origin, east and north up', () {
    final frame = LocalFrame(8.3, 47.0);
    final (x0, z0) = frame.toLocal(8.3, 47.0);
    expect(x0, closeTo(0, 1e-6));
    expect(z0, closeTo(0, 1e-6));
    final (x, z) = frame.toLocal(8.31, 47.01);
    expect(x, closeTo(760, 15)); // 0.01 degrees east at 47 N
    expect(z, closeTo(1112, 15)); // 0.01 degrees north
  });
}
