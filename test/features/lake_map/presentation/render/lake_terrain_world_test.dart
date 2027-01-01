import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_tile_source.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_world.dart';

import '../lake_map_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final good = Uint8List.fromList(
    img.encodePng(img.Image(width: 4, height: 4)),
  );
  final bad = Uint8List.fromList([1, 2, 3, 4]);

  test('a lake becomes a terrain with its own box, level and zoom range', () {
    final water = lakeWater();
    final terrain = lakeTerrainOf(
      water,
      readTile: (z, x, y) async => null,
      rejectTile: (z, x, y) async {},
    );
    expect(terrain.id, water.id);
    expect(terrain.revision, LakePackCoverage.revisionOf(water));
    expect(terrain.bounds, water.bbox);
    expect(terrain.waterLevelM, water.waterLevelM);
    expect(terrain.rootZoom, water.minZoom);
    expect(terrain.maxZoom, water.maxZoom);
    expect(terrain.fineLevels, 2);
  });

  test('its tiles hold the roots over the lake\'s box and never change', () {
    final water = lakeWater();
    final tiles = lakeTerrainOf(
      water,
      readTile: (z, x, y) async => null,
      rejectTile: (z, x, y) async {},
    ).openTiles();
    final b = water.bbox;
    expect(
      tiles.roots,
      tilesCovering(b.west, b.south, b.east, b.north, water.minZoom),
    );
    expect(tiles.roots, isNotEmpty);
    expect(tiles.takeChanged(), isEmpty);
    // An archive holds what its zoom range says: every tile may be split.
    expect(tiles.finerThan(const TileId(12, 1, 2)), isTrue);
    var woken = 0;
    tiles
      ..onChanged = (() => woken++)
      // An archive has nothing to follow.
      ..lookAt(longitude: b.west, latitude: b.south, rangeMeters: 100)
      ..close();
    expect(woken, 0);
    expect(tiles.takeChanged(), isEmpty);
  });

  test('its tile source reads the lake through the given reader', () async {
    final asked = <String>[];
    final terrain = lakeTerrainOf(
      lakeWater(),
      readTile: (z, x, y) async {
        asked.add('$z/$x/$y');
        return good;
      },
      rejectTile: (z, x, y) async {},
    );
    final TerrainTileSource source = terrain.openTiles();
    expect(await source.decode(const TileId(12, 1, 2)), isNotNull);
    expect(asked, ['12/1/2']);
  });

  test(
    'damaged bytes are reported to the rejecter and the read fails',
    () async {
      final rejected = <String>[];
      final source = lakeTerrainOf(
        lakeWater(),
        readTile: (z, x, y) async => bad,
        rejectTile: (z, x, y) async => rejected.add('$z/$x/$y'),
      ).openTiles();
      await expectLater(
        source.decode(const TileId(12, 1, 2)),
        throwsStateError,
      );
      expect(rejected, ['12/1/2']);
    },
  );

  test('its tile source keeps the finest tiles, so their cut-outs read them '
      'once', () async {
    // The virtual levels are cut from the finest archive tiles: read again
    // for every cut, a close view would fetch and decode each one many times.
    final water = lakeWater();
    var reads = 0;
    final source = lakeTerrainOf(
      water,
      readTile: (z, x, y) async {
        reads++;
        return good;
      },
      rejectTile: (z, x, y) async {},
    ).openTiles();
    final finest = TileId(water.maxZoom, 3, 4);
    await source.decode(finest);
    await source.decode(finest);
    expect(reads, 1);
  });

  test('every view gets a tile source of its own', () {
    final terrain = lakeTerrainOf(
      lakeWater(),
      readTile: (z, x, y) async => null,
      rejectTile: (z, x, y) async {},
    );
    expect(terrain.openTiles(), isNot(same(terrain.openTiles())));
  });
}
