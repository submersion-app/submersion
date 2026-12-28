import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_tile.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh.dart';

import 'sea_fixtures.dart';

/// A grid 0.04 degrees wide from longitude 20 and 0.02 tall from [south]:
/// wide enough that its east and west edges never set a blend weight at
/// longitude 20.02.
SeaGrid flat(
  double south,
  double depth, {
  SeaGridKind kind = SeaGridKind.lattice,
  double? Function(int row, int col)? at,
}) => SeaGrid(
  grid(south: south, west: 20, rows: 20, depth: at ?? (_, _) => depth),
  kind,
);

/// The zoom 13 tile over a point.
TileId tileOver(double lat, double lon) =>
    tilesCovering(lon, lat, lon, lat, 13).single;

void main() {
  group('seaDepthAt', () {
    test('two grids of one kind ramp from one to the other across their '
        'overlap', () {
      // A covers latitudes 9.9995 to 10.0195, B 10.0095 to 10.0295: about
      // 1.1 km shared.
      final grids = [flat(10.0, 10), flat(10.01, 20)];
      double at(double lat) => seaDepthAt(grids, lat, 20.02);
      expect(at(10.005), 10);
      expect(at(10.025), 20);
      expect(at(10.0145), closeTo(15, 0.01));
      expect(at(10.0096), closeTo(10, 0.2));
      expect(at(10.0194), closeTo(20, 0.2));
      final ramp = [for (var i = 0; i <= 10; i++) at(10.0095 + i * 0.001)];
      for (var i = 1; i < ramp.length; i++) {
        expect(ramp[i], greaterThanOrEqualTo(ramp[i - 1]));
      }
    });

    test('a cell only one grid measured keeps that grid\'s depth', () {
      final grids = [
        flat(10.0, 10, at: (r, c) => r >= 12 ? null : 10),
        flat(10.01, 20),
      ];
      expect(seaDepthAt(grids, 10.016, 20.02), 20);
      // And the other way round, whichever grid comes first.
      expect(seaDepthAt(grids.reversed.toList(), 10.016, 20.02), 20);
    });

    test('a point no grid measured has no depth', () {
      expect(seaDepthAt([flat(10.0, 10)], 10.5, 20.02).isNaN, isTrue);
      expect(seaDepthAt(const [], 10.0, 20.0).isNaN, isTrue);
      final holed = flat(10.0, 10, at: (r, c) => null);
      expect(seaDepthAt([holed], 10.01, 20.02).isNaN, isTrue);
    });

    test('the place\'s own grid wins inside it and gives way towards its '
        'edge', () {
      final wide = SeaGrid(
        grid(
          south: 9.95,
          west: 19.95,
          rows: 140,
          cols: 140,
          depth: (_, _) => 20,
        ),
        SeaGridKind.lattice,
      );
      final own = SeaGrid(
        grid(south: 10, west: 20, depth: (_, _) => 10),
        SeaGridKind.place,
      );
      for (final grids in [
        [wide, own],
        [own, wide],
      ]) {
        double at(double lat) => seaDepthAt(grids, lat, 20.0195);
        expect(at(10.0195), 10, reason: 'more than a kilometre inside');
        expect(at(9.99951), closeTo(20, 0.05), reason: 'at its southern edge');
        expect(
          at(9.9995 + 500 / 111320),
          closeTo(15, 0.1),
          reason: 'half way up the ramp',
        );
        expect(at(9.99), 20, reason: 'outside it');
      }
    });

    test('where the place\'s own grid has a hole, the other grid shows', () {
      final wide = SeaGrid(
        grid(
          south: 9.95,
          west: 19.95,
          rows: 140,
          cols: 140,
          depth: (_, _) => 20,
        ),
        SeaGridKind.lattice,
      );
      final own = SeaGrid(
        grid(
          south: 10,
          west: 20,
          depth: (r, c) => r == 20 && c == 20 ? null : 10,
        ),
        SeaGridKind.place,
      );
      expect(seaDepthAt([wide, own], 10.02, 20.02), 20);
      expect(seaDepthAt([own], 10.02, 20.02).isNaN, isTrue);
      // Across the hole's edge it is one measured depth or the other, never
      // a value between them.
      final across = [
        for (var i = 0; i <= 20; i++)
          seaDepthAt([wide, own], 10.02, 20.019 + i * 0.0001),
      ];
      expect(across.toSet(), {10.0, 20.0});
      expect(across.where((d) => d == 20).length, inInclusiveRange(9, 11));
    });

    test('a patch within a patch within the own square: the finest wins, '
        'each gives way at its edge', () {
      // Own square 0.08 degrees a side (8.9 km), depth 30. A patch 0.036
      // degrees a side (4 km), depth 20. A patch 0.009 degrees a side
      // (1 km), depth 10. All centred on 10.04, 20.04.
      SeaGrid centred(
        double side,
        double depth,
        SeaGridKind kind, [
        int level = 0,
      ]) {
        final cells = (side / 0.0005).round();
        return SeaGrid(
          grid(
            south: 10.04 - side / 2 + 0.00025,
            west: 20.04 - side / 2 + 0.00025,
            rows: cells,
            cols: cells,
            cell: 0.0005,
            depth: (_, _) => depth,
          ),
          kind,
          level: level,
        );
      }

      final own = centred(0.08, 30, SeaGridKind.place);
      final wide = centred(0.036, 20, SeaGridKind.patch);
      final fine = centred(0.009, 10, SeaGridKind.patch, 1);
      for (final grids in [
        [own, wide, fine],
        [fine, own, wide],
      ]) {
        double at(double lat) => seaDepthAt(grids, lat, 20.04);
        expect(at(10.04), 10, reason: 'the centre of the 1 km patch');
        // A 1 km patch fades over an eighth of its side: about 125 m.
        expect(
          at(10.04 + 0.0045 - 0.0001),
          closeTo(20, 1.0),
          reason: 'at its edge',
        );
        expect(at(10.04 + 0.0045 + 0.0005), 20, reason: 'just outside it');
        expect(
          at(10.04 + 0.018 - 0.0001),
          closeTo(30, 1.0),
          reason: 'at the edge of the 4 km patch',
        );
        expect(at(10.04 + 0.03), 30, reason: 'the own square alone');
        final ramp = [for (var i = 0; i <= 40; i++) at(10.04 + i * 0.0005)];
        for (var i = 1; i < ramp.length; i++) {
          expect(ramp[i], greaterThanOrEqualTo(ramp[i - 1] - 1e-9));
          expect(ramp[i] - ramp[i - 1], lessThan(6), reason: 'no step');
        }
      }
    });

    test('three ranks, each partly through: every one has its share', () {
      // A lattice square, the own square ending inside it, and a patch
      // ending inside that: a point in both fade bands at once.
      final lattice = SeaGrid(
        grid(south: 9.9, west: 19.9, rows: 240, cols: 240, depth: (_, _) => 40),
        SeaGridKind.lattice,
      );
      final own = SeaGrid(
        grid(south: 10, west: 20, depth: (_, _) => 30),
        SeaGridKind.place,
      );
      final patch = SeaGrid(
        grid(
          // Its northern edge lies 300 m short of the own square's.
          south: 10.0395 - 300 / 111320 - 0.0195,
          west: 20.01,
          rows: 20,
          cols: 20,
          depth: (_, _) => 10,
        ),
        SeaGridKind.patch,
      );
      // 400 m inside the own square's northern edge (weight 0.4 of 1000 m)
      // and 100 m inside the patch's (its fade is 274 m: weight 0.365).
      const lat = 10.0395 - 400 / 111320;
      final ownWeight = own.insetMeters(lat, 20.02) / 1000;
      final patchWeight =
          patch.insetMeters(lat, 20.02) / (patch.shortSideMeters / 8);
      expect(ownWeight, closeTo(0.4, 0.01));
      expect(patchWeight, inExclusiveRange(0.1, 0.9));
      final below = 40 + (30 - 40) * ownWeight;
      final expected = below + (10 - below) * patchWeight;
      for (final grids in [
        [lattice, own, patch],
        [patch, lattice, own],
      ]) {
        expect(seaDepthAt(grids, lat, 20.02), closeTo(expected, 1e-6));
      }
    });

    test('where a patch has a hole the own square shows', () {
      final own = SeaGrid(
        grid(south: 10, west: 20, depth: (_, _) => 30),
        SeaGridKind.place,
      );
      final patch = SeaGrid(
        grid(
          south: 10.01,
          west: 20.01,
          rows: 20,
          cols: 20,
          depth: (r, c) => r == 10 && c == 10 ? null : 10,
        ),
        SeaGridKind.patch,
      );
      expect(seaDepthAt([own, patch], 10.02, 20.02), 30);
      expect(seaDepthAt([own, patch], 10.02, 20.025), closeTo(10, 0.01));
    });
  });

  group('seaTileFrom', () {
    test('a tile is Terrarium elevation below zero, with a border of one '
        'pixel', () {
      final id = tileOver(10.02, 20.02);
      final all = SeaGrid(
        grid(
          south: 9.9,
          west: 19.9,
          rows: 240,
          cols: 240,
          depth: (_, _) => 25.5,
        ),
        SeaGridKind.place,
      );
      final tile = seaTileFrom(id, [all], pixels: 8)!;
      expect(tile.size, 10);
      expect(tile.pad, 1);
      expect(tile.rgba.length, 10 * 10 * 4);
      for (var i = 0; i < 100; i++) {
        final o = i * 4;
        expect(
          terrariumElevation(tile.rgba[o], tile.rgba[o + 1], tile.rgba[o + 2]),
          closeTo(-25.5, 1 / 256),
        );
        expect(tile.rgba[o + 3], 255);
      }
      expect(seaTileFrom(id, [all])!.size, kSeaTilePixels + 2);
    });

    test('land above the water is elevation above zero', () {
      final id = tileOver(10.02, 20.02);
      final hill = SeaGrid(
        grid(
          south: 9.9,
          west: 19.9,
          rows: 240,
          cols: 240,
          depth: (_, _) => -120,
        ),
        SeaGridKind.place,
      );
      final rgba = seaTileFrom(id, [hill], pixels: 8)!.rgba;
      expect(terrariumElevation(rgba[0], rgba[1], rgba[2]), closeTo(120, 0.01));
    });

    test('pixels no grid measured stay clear, and a tile with none is no '
        'tile', () {
      final id = tileOver(10.02, 20.02);
      final middle = mercXToLon(-kOrigin + (id.x + 0.5) * tileMercSize(13));
      final west = SeaGrid(
        grid(
          south: 9.9,
          west: 19.9,
          rows: 240,
          cols: ((middle - 19.9) / 0.001).round(),
          depth: (_, _) => 5,
        ),
        SeaGridKind.place,
      );
      final tile = seaTileFrom(id, [west], pixels: 8)!;
      int alpha(int x, int y) => tile.rgba[(y * 10 + x) * 4 + 3];
      expect(alpha(2, 5), 255);
      expect(alpha(8, 5), 0);
      expect(
        seaTileFrom(TileId(13, id.x + 40, id.y), [west], pixels: 8),
        isNull,
      );
      expect(seaTileFrom(id, const [], pixels: 8), isNull);
    });

    test('a grid that reaches only the border of a tile makes no tile', () {
      final id = tileOver(10.02, 20.02);
      final westEdge = mercXToLon(-kOrigin + id.x * tileMercSize(13));
      // Ends a tenth of a pixel inside the tile: only the western border
      // pixel's centre, half a pixel outside, lies on it.
      const pixel = 360 / ((1 << 13) * 8);
      final sliver = SeaGrid(
        grid(
          south: 9.99,
          west: westEdge - 0.05,
          rows: 700,
          cols: ((0.05 + pixel * 0.1) / 0.0001).round(),
          cell: 0.0001,
          depth: (_, _) => 5,
        ),
        SeaGridKind.place,
      );
      expect(sliver.depthAt(10.02, westEdge - pixel / 2), 5);
      expect(seaTileFrom(id, [sliver], pixels: 8), isNull);
    });

    test('neighbouring tiles share the heights of their common edge', () {
      final left = tileOver(10.02, 20.02);
      final right = TileId(13, left.x + 1, left.y);
      final e = mercXToLon(-kOrigin + (left.x + 1) * tileMercSize(13));
      // One grid over both, and one that ends inside the right tile.
      final grids = [
        SeaGrid(
          grid(
            south: 9.9,
            west: 19.9,
            rows: 240,
            cols: 240,
            depth: (r, c) => 5.0 + r * 0.3 + c * 0.7,
          ),
          SeaGridKind.lattice,
        ),
        SeaGrid(
          grid(
            south: 9.9,
            west: e - 0.02,
            rows: 240,
            cols: 30,
            depth: (r, c) => 40.0 + r,
          ),
          SeaGridKind.place,
        ),
      ];
      TileMeshData mesh(TileId id) => buildTileMesh(
        TileMeshJob(
          rgba: seaTileFrom(id, grids, pixels: 16)!.rgba,
          size: 18,
          pad: 1,
          groundSize: 4800,
          resolution: 8,
          waterLevel: 0,
          exaggeration: 1,
          zoom: 13,
        ),
      );
      final a = mesh(left), b = mesh(right);
      final n = a.gridSize;
      var differs = false;
      for (var row = 0; row < n; row++) {
        final east = a.heightGrid[row * n + n - 1];
        expect(east, closeTo(b.heightGrid[row * n], 1e-4));
        if ((east - a.heightGrid[row * n]).abs() > 1) differs = true;
      }
      expect(differs, isTrue, reason: 'the terrain is not flat');

      // And the tile to the south, along its northern edge.
      final c = mesh(TileId(13, left.x, left.y + 1));
      differs = false;
      for (var col = 0; col < n; col++) {
        final south = a.heightGrid[(n - 1) * n + col];
        expect(south, closeTo(c.heightGrid[col], 1e-4));
        if ((south - a.heightGrid[col]).abs() > 1) differs = true;
      }
      expect(differs, isTrue, reason: 'nor flat from north to south');
    });
  });
}
