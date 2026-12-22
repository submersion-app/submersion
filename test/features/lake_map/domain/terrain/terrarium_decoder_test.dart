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

  test('terrariumHasData finds a single pixel with data', () {
    final none = Uint8List(4 * 4 * 4); // all zero: the no-data value
    expect(terrariumHasData(none), isFalse);
    final one = Uint8List.fromList(none)
      ..[4 * 9] =
          128 // pixel 9 at 0 m
      ..[4 * 9 + 3] = 255;
    expect(terrariumHasData(one), isTrue);
  });
}
