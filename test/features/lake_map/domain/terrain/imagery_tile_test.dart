import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/imagery_tile.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

void main() {
  group('imageryTileFor', () {
    test('a terrain tile up to the imagery cap drapes its own map tile', () {
      final ref = imageryTileFor(const TileId(15, 17000, 11500), maxZoom: 18);
      expect(ref.tile, const TileId(15, 17000, 11500));
      expect(ref.u0, 0);
      expect(ref.v0, 0);
      expect(ref.scale, 1);
    });

    test('a deeper tile drapes its part of the ancestor at the cap', () {
      // Two levels below the cap: a quarter of the ancestor on each side,
      // here the second column and the fourth row.
      final ref = imageryTileFor(
        const TileId(15, 4 * 100 + 1, 4 * 200 + 3),
        maxZoom: 13,
      );
      expect(ref.tile, const TileId(13, 100, 200));
      expect(ref.scale, 0.25);
      expect(ref.u0, 0.25);
      expect(ref.v0, 0.75);
    });

    test('the parts of an ancestor tile it without gaps', () {
      for (var x = 0; x < 8; x++) {
        for (var y = 0; y < 8; y++) {
          final ref = imageryTileFor(
            TileId(17, 8 * 5 + x, 8 * 9 + y),
            maxZoom: 14,
          );
          expect(ref.tile, const TileId(14, 5, 9));
          expect(ref.u0, x / 8);
          expect(ref.v0, y / 8);
          expect(ref.scale, 1 / 8);
        }
      }
    });
  });

  group('imageryFinerThan', () {
    test('a tile above the imagery cap has a finer picture below it', () {
      expect(imageryFinerThan(const TileId(13, 1, 1), maxZoom: 19), isTrue);
      expect(imageryFinerThan(const TileId(18, 1, 1), maxZoom: 19), isTrue);
    });

    test('at the cap and below it the children share its picture', () {
      expect(imageryFinerThan(const TileId(13, 1, 1), maxZoom: 13), isFalse);
      expect(imageryFinerThan(const TileId(15, 1, 1), maxZoom: 13), isFalse);
    });
  });
}
