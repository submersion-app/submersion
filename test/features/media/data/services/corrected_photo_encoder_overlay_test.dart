import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/features/media/data/services/corrected_photo_encoder.dart';
import 'package:submersion/features/media/domain/color/color_matrix.dart';

/// An exported photo carries its overlay drawn in (issue #5143).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  PhotoOverlaySprite solid(
    List<int> rgba, {
    required double left,
    required double top,
    double size = 10,
  }) => PhotoOverlaySprite(
    rgba: Uint8List.fromList([for (var i = 0; i < 4 * 4; i++) rgba[i % 4]]),
    width: 2,
    height: 2,
    left: left,
    top: top,
    drawWidth: size,
    drawHeight: size,
  );

  group('blendSpritesInPlace', () {
    test('an opaque sprite covers its rect and nothing else', () {
      final pixels = Uint8List.fromList(List.filled(100 * 100 * 4, 128));
      blendSpritesInPlace(pixels, 100, 100, [
        solid(const [255, 0, 0, 255], left: 20, top: 20),
      ]);
      int at(int x, int y, int c) => pixels[(y * 100 + x) * 4 + c];
      expect([at(25, 25, 0), at(25, 25, 1), at(25, 25, 2)], [255, 0, 0]);
      expect([at(80, 80, 0), at(80, 80, 1), at(80, 80, 2)], [128, 128, 128]);
      expect(at(19, 25, 0), 128);
      expect(at(30, 25, 0), 128);
    });

    test('a half-clear premultiplied sprite is blended over', () {
      final pixels = Uint8List.fromList(List.filled(10 * 10 * 4, 200));
      blendSpritesInPlace(pixels, 10, 10, [
        solid(const [0, 0, 0, 128], left: 0, top: 0),
      ]);
      // Black at half alpha over 200: about 100.
      expect(pixels[(5 * 10 + 5) * 4], closeTo(100, 2));
    });

    test('a sprite past the edge is cut off, not wrapped', () {
      final pixels = Uint8List.fromList(List.filled(10 * 10 * 4, 50));
      blendSpritesInPlace(pixels, 10, 10, [
        solid(const [255, 255, 255, 255], left: 6, top: 6),
      ]);
      expect(pixels[(9 * 10 + 9) * 4], 255);
      expect(pixels[(0 * 10 + 0) * 4], 50);
    });
  });

  test(
    'the overlay is drawn on the photo, its size given to the builder',
    () async {
      final source = Uint8List.fromList(
        img.encodeJpg(
          img.Image(width: 100, height: 60)
            ..clear(img.ColorRgb8(128, 128, 128)),
          quality: 95,
        ),
      );
      late int seenWidth, seenHeight;
      final out = await encodeCorrectedPhoto(
        bytes: source,
        matrix: ColorMatrix.identity,
        filename: 'reef.jpg',
        mime: 'image/jpeg',
        overlay: (width, height) async {
          seenWidth = width;
          seenHeight = height;
          return [
            solid(const [255, 0, 0, 255], left: 20, top: 20, size: 20),
          ];
        },
      );
      expect((seenWidth, seenHeight), (100, 60));
      final decoded = img.decodeJpg(out!.bytes)!;
      final inside = decoded.getPixel(30, 30);
      expect(inside.r, greaterThan(220));
      expect(inside.g, lessThan(40));
      final outside = decoded.getPixel(80, 50);
      expect(outside.r, closeTo(128, 6));
    },
  );
}
