import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/archive_tile_decoder.dart';

import '../lake_map_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final good = Uint8List.fromList(
    img.encodePng(img.Image(width: 4, height: 4)),
  );
  final bad = Uint8List.fromList([1, 2, 3, 4]);

  test('a retry after rejected bytes reads the tile from the source', () async {
    final temp = await Directory.systemTemp.createTemp('lake_decoder_');
    addTearDown(() => temp.delete(recursive: true));
    final cache = LakeTileCache(temp);
    final water = lakeWater();
    var origin = bad;
    // As LakeTileRepository reads: cached bytes first, else the archive's,
    // which are cached before anyone decodes them.
    Future<Uint8List?> read(int z, int x, int y) async {
      final cached = await cache.get(water, z, x, y);
      if (cached != null) return cached;
      await cache.put(water, z, x, y, origin);
      return origin;
    }

    for (final id in const [TileId(10, 1, 2), TileId(17, 3, 4)]) {
      origin = bad;
      final decoder = ArchiveTileDecoder(
        readTile: read,
        rejectTile: (z, x, y) => cache.remove(water, z, x, y),
        maxZoom: 17,
        roots: const [TileId(10, 0, 0)],
      );
      await expectLater(decoder.decode(id), throwsStateError);
      origin = good;
      expect((await decoder.decode(id))?.size, 4, reason: '$id');
    }
  });

  test('an archive never changes under a view: it is whole from the '
      'start', () async {
    final decoder = ArchiveTileDecoder(
      readTile: (z, x, y) async => good,
      rejectTile: (z, x, y) async {},
      maxZoom: 17,
      roots: const [TileId(10, 0, 0)],
    );
    expect(decoder.roots, const [TileId(10, 0, 0)]);
    expect(decoder.loading, isFalse);
    expect(decoder.takeChanged(), isEmpty);
    expect(decoder.onChanged, isNull);
    // Every tile may be split: the selector stops at the finest zoom.
    expect(decoder.finerThan(const TileId(10, 0, 0)), isTrue);
    // Where the camera looks is nothing to an archive.
    decoder.lookAt(latitude: 47, longitude: 9, rangeMeters: 500);
    expect(await decoder.decode(const TileId(17, 1, 0)), isNotNull);
    decoder.close();
    expect(await decoder.decode(const TileId(17, 1, 0)), isNotNull);
  });

  test('bytes that decode are not rejected, nor is a missing tile', () async {
    var rejected = 0;
    final decoder = ArchiveTileDecoder(
      readTile: (z, x, y) async => x == 0 ? null : good,
      rejectTile: (z, x, y) async => rejected++,
      maxZoom: 17,
      roots: const [TileId(10, 0, 0)],
    );
    expect(await decoder.decode(const TileId(17, 0, 0)), isNull);
    expect(await decoder.decode(const TileId(17, 1, 0)), isNotNull);
    expect(rejected, 0);
  });

  test('keeps the finest tiles, so their cut-outs read them once', () async {
    var reads = 0;
    final decoder = ArchiveTileDecoder(
      readTile: (z, x, y) async {
        reads++;
        return good;
      },
      rejectTile: (z, x, y) async {},
      maxZoom: 17,
      roots: const [TileId(10, 0, 0)],
    );
    await decoder.decode(const TileId(17, 1, 1));
    await decoder.decode(const TileId(17, 1, 1));
    expect(reads, 1);
  });
}
