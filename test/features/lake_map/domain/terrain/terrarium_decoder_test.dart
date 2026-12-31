import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';

void main() {
  test('Terrarium pixels give metres, the lowest value gives no data', () {
    expect(terrariumElevation(128, 0, 0), 0); // 32768 - 32768
    expect(terrariumElevation(128, 10, 128), closeTo(10.5, 1e-9));
    expect(terrariumElevation(127, 255, 0), -1);
    expect(terrariumElevation(0, 0, 0).isNaN, isTrue);
  });

  test('decodes a square image to straight RGBA', () {
    final image = img.Image(width: 4, height: 4, numChannels: 4)
      ..setPixelRgba(1, 2, 128, 7, 64, 255);
    final decoded = decodeTileImage(Uint8List.fromList(img.encodePng(image)))!;
    expect(decoded.size, 4);
    expect(decoded.rgba.length, 4 * 4 * 4);
    const o = (2 * 4 + 1) * 4;
    expect(decoded.rgba.sublist(o, o + 4), [128, 7, 64, 255]);
  });

  test('a three channel image gets an opaque alpha', () {
    final image = img.Image(width: 2, height: 2)..setPixelRgb(0, 0, 1, 2, 3);
    final decoded = decodeTileImage(Uint8List.fromList(img.encodePng(image)))!;
    expect(decoded.rgba.sublist(0, 4), [1, 2, 3, 255]);
  });

  test('bad bytes and non square images give null, never throw', () {
    expect(decodeTileImage(Uint8List(0)), isNull);
    expect(decodeTileImage(Uint8List.fromList([1, 2, 3, 4, 5])), isNull);
    final wide = img.Image(width: 4, height: 2);
    expect(decodeTileImage(Uint8List.fromList(img.encodePng(wide))), isNull);
  });

  test('an elevation written as Terrarium reads back within a 256th of a '
      'metre', () {
    final rgba = Uint8List(8);
    for (final e in [-10994.0, -25.5, 0.0, 0.004, 8848.86]) {
      writeTerrarium(rgba, 4, e);
      expect(
        terrariumElevation(rgba[4], rgba[5], rgba[6]),
        closeTo(e, 1 / 256),
      );
      expect(rgba[7], 255);
    }
    expect(rgba.sublist(0, 4), [0, 0, 0, 0], reason: 'only its own pixel');
    writeTerrarium(rgba, 4, double.nan);
    expect(rgba.sublist(4), [0, 0, 0, 0]);
  });

  test('a decoded tile has no border unless it says so', () {
    expect(DecodedTile(Uint8List(4), 1).pad, 0);
    expect(DecodedTile(Uint8List(36), 3, pad: 1).pad, 1);
  });
}
