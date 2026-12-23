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
    expect(terrariumHasData(none, 4), isFalse);
    final one = Uint8List.fromList(none)
      ..[4 * 9] =
          128 // pixel 9 at 0 m
      ..[4 * 9 + 3] = 255;
    expect(terrariumHasData(one, 4), isTrue);
  });

  test('terrariumHasData leaves out a borrowed border and transparent '
      'pixels', () {
    Uint8List at(int x, int y, {int alpha = 255}) => Uint8List(4 * 4 * 4)
      ..[4 * (y * 4 + x)] = 128
      ..[4 * (y * 4 + x) + 3] = alpha;
    // A cut beside the data: only its border column has any.
    expect(terrariumHasData(at(0, 2), 4, pad: 1), isFalse);
    expect(terrariumHasData(at(3, 1), 4, pad: 1), isFalse);
    expect(terrariumHasData(at(1, 3), 4, pad: 1), isFalse);
    expect(terrariumHasData(at(2, 1), 4, pad: 1), isTrue);
    // The mesh takes a transparent pixel as no data.
    expect(terrariumHasData(at(2, 1, alpha: 0), 4), isFalse);
  });
}
