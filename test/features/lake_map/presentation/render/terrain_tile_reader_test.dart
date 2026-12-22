import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/terrain_tile_reader.dart';

void main() {
  const id = TileId(12, 2150, 1435);
  final good = Uint8List.fromList([1]);
  final damaged = Uint8List.fromList([0]);

  /// A store whose cached bytes are [cached] until they are forgotten, and
  /// [archive] from then on.
  ({TerrainTileReader reader, List<TileId> forgotten}) reader({
    required Uint8List? cached,
    required Uint8List? archive,
    bool forgetFails = false,
  }) {
    var bytes = cached;
    final forgotten = <TileId>[];
    return (
      reader: TerrainTileReader(
        read: (z, x, y) async => bytes,
        forget: (z, x, y) async {
          forgotten.add(TileId(z, x, y));
          if (forgetFails) throw Exception('disk');
          bytes = archive;
        },
        decode: (bytes) async =>
            bytes.first == 0 ? null : DecodedTile(Uint8List(4), 1),
      ),
      forgotten: forgotten,
    );
  }

  test('a tile the archive does not have is no data', () async {
    final r = reader(cached: null, archive: null);
    expect(await r.reader.tile(id), isNull);
    expect(r.forgotten, isEmpty);
  });

  test('a damaged cached tile is dropped and read again', () async {
    final r = reader(cached: damaged, archive: good);
    await expectLater(
      r.reader.tile(id),
      throwsA(isA<DamagedTileException>()),
      reason: 'a failed read, which is tried again, not a hole in the lake',
    );
    expect(r.forgotten, [id]);
    expect((await r.reader.tile(id))?.size, 1);
    expect(r.forgotten, [id]);
  });

  test('a tile damaged in the archive itself is left out as no data', () async {
    final r = reader(cached: damaged, archive: damaged);
    await expectLater(r.reader.tile(id), throwsA(isA<DamagedTileException>()));
    expect(await r.reader.tile(id), isNull);
    expect(r.forgotten, [id], reason: 'asked for once, not on every read');
  });

  test('damage found after a good read is news again', () async {
    var bytes = damaged;
    var forgotten = 0;
    final reader = TerrainTileReader(
      read: (_, _, _) async => bytes,
      forget: (_, _, _) async => forgotten++,
      decode: (bytes) async =>
          bytes.first == 0 ? null : DecodedTile(Uint8List(4), 1),
    );
    await expectLater(reader.tile(id), throwsA(isA<DamagedTileException>()));
    bytes = good;
    expect(await reader.tile(id), isNotNull);
    bytes = damaged;
    await expectLater(reader.tile(id), throwsA(isA<DamagedTileException>()));
    expect(forgotten, 2);
  });

  test('a cache that cannot drop the tile does not hide the damage', () async {
    final r = reader(cached: damaged, archive: good, forgetFails: true);
    await expectLater(r.reader.tile(id), throwsA(isA<DamagedTileException>()));
    expect(await r.reader.tile(id), isNull);
  });

  test('a read that started before the drop is not a fresh one', () async {
    final r = reader(cached: damaged, archive: good);
    final both = [
      for (var i = 0; i < 2; i++)
        expectLater(r.reader.tile(id), throwsA(isA<DamagedTileException>())),
    ];
    await Future.wait(both);
    expect(await r.reader.tile(id), isNotNull);
  });

  group('the platform codec', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    Uint8List png(int width, int height) {
      final image = img.Image(width: width, height: height, numChannels: 4)
        ..clear(img.ColorRgba8(128, 10, 20, 255));
      return img.encodePng(image);
    }

    test('decodes a square tile to straight RGBA', () async {
      final tile = await decodeTileWithPlatformCodec(png(4, 4));
      expect(tile?.size, 4);
      expect(tile?.rgba.take(4), [128, 10, 20, 255]);
    });

    test('takes neither a tile that is not square nor other bytes', () async {
      expect(await decodeTileWithPlatformCodec(png(4, 2)), isNull);
      expect(
        await decodeTileWithPlatformCodec(Uint8List.fromList([1, 2, 3])),
        isNull,
      );
    });
  });
}
