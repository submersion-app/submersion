import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/images/transparent_backing.dart';

/// RGBA bytes for a [width] x [height] image whose every pixel is [pixel].
Uint8List _rgba(int width, int height, List<int> pixel) {
  final bytes = Uint8List(width * height * 4);
  for (var i = 0; i < bytes.length; i += 4) {
    bytes.setRange(i, i + 4, pixel);
  }
  return bytes;
}

void main() {
  group('backingForRgba', () {
    test('an opaque image needs no backing', () {
      expect(backingForRgba(_rgba(8, 8, [255, 255, 255, 255]), 8, 8), isNull);
      expect(backingForRgba(_rgba(8, 8, [10, 20, 30, 255]), 8, 8), isNull);
    });

    test('a white logo on transparency gets the dark backing (#5153)', () {
      final bytes = _rgba(8, 8, [0, 0, 0, 0]);
      // Half the pixels are opaque white strokes; the rest stay transparent.
      for (var i = 0; i < bytes.length ~/ 2; i += 4) {
        bytes.setRange(i, i + 4, [255, 255, 255, 255]);
      }
      expect(backingForRgba(bytes, 8, 8), darkAvatarBacking);
    });

    test('a dark logo on transparency gets the light backing', () {
      final bytes = _rgba(8, 8, [0, 0, 0, 0]);
      for (var i = 0; i < bytes.length ~/ 2; i += 4) {
        bytes.setRange(i, i + 4, [12, 40, 90, 255]);
      }
      expect(backingForRgba(bytes, 8, 8), lightAvatarBacking);
    });

    test('a fully transparent image gets the light backing', () {
      expect(
        backingForRgba(_rgba(8, 8, [0, 0, 0, 0]), 8, 8),
        lightAvatarBacking,
      );
    });

    test('invisible colour under alpha 0 does not vote', () {
      // Exporters often store transparent pixels as white with alpha 0. Only
      // the dark strokes are visible, so the backing must be light.
      final bytes = _rgba(8, 8, [255, 255, 255, 0]);
      bytes.setRange(0, 4, [0, 0, 0, 255]);
      expect(backingForRgba(bytes, 8, 8), lightAvatarBacking);
    });

    test('a single translucent pixel is enough to need a backing', () {
      final bytes = _rgba(8, 8, [200, 200, 200, 255]);
      bytes.setRange(0, 4, [200, 200, 200, 128]);
      expect(backingForRgba(bytes, 8, 8), isNotNull);
    });

    test('an empty image needs no backing', () {
      expect(backingForRgba(Uint8List(0), 0, 0), isNull);
      expect(backingForRgba(Uint8List(0), 0, 5), isNull);
    });

    test('a buffer shorter than width x height x 4 is an argument error', () {
      expect(
        () => backingForRgba(Uint8List(12), 2, 2),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('a light logo with only small transparent corners stays on white', () {
      // A white card with transparent rounded corners: the backing only
      // shows in the corners, and white keeps them seamless as before.
      final bytes = _rgba(10, 10, [255, 255, 255, 255]);
      for (final corner in [0, 9, 90, 99]) {
        bytes.setRange(corner * 4, corner * 4 + 4, [0, 0, 0, 0]);
      }
      expect(backingForRgba(bytes, 10, 10), lightAvatarBacking);
    });
  });
}
