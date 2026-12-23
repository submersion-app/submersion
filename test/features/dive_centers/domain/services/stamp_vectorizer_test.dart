import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/features/dive_centers/domain/services/stamp_vectorizer.dart';
import 'package:submersion/features/dive_centers/domain/value_objects/stamp_svg.dart';

Uint8List png(img.Image image) => img.encodePng(image);

img.Image paper(int size) {
  final image = img.Image(width: size, height: size);
  img.fill(image, color: img.ColorRgb8(245, 245, 245));
  return image;
}

void ring(img.Image image, int cx, int cy, int r, img.Color ink) {
  img.fillCircle(image, x: cx, y: cy, radius: r, color: ink);
  img.fillCircle(
    image,
    x: cx,
    y: cy,
    radius: r - 15,
    color: img.ColorRgb8(245, 245, 245),
  );
}

int pathCount(String svg) => 'M'.allMatches(svg).length;

void main() {
  test('a ring becomes an outline and a hole in a valid stamp', () {
    final image = paper(400);
    ring(image, 200, 200, 100, img.ColorRgb8(30, 60, 160));

    final outcome = vectorizeStampSync(png(image));

    expect(outcome, isA<StampVectorized>());
    final stamp = (outcome as StampVectorized).stamp;
    expect(StampSvg.parse(stamp.source), isNotNull);
    expect(pathCount(stamp.source), 2);
    expect(stamp.source, contains('fill-rule="evenodd"'));
  });

  test('a figure eight keeps both holes', () {
    final image = paper(400);
    ring(image, 200, 130, 70, img.ColorRgb8(20, 20, 20));
    ring(image, 200, 260, 70, img.ColorRgb8(20, 20, 20));
    // The two rings overlap where they meet; paint the overlap as ink.
    img.fillRect(
      image,
      x1: 170,
      y1: 185,
      x2: 230,
      y2: 205,
      color: img.ColorRgb8(20, 20, 20),
    );

    final outcome = vectorizeStampSync(png(image)) as StampVectorized;

    expect(pathCount(outcome.stamp.source), 3);
  });

  test('the viewBox hugs the ink with a small margin', () {
    final image = paper(400);
    ring(image, 200, 200, 100, img.ColorRgb8(20, 20, 20));

    final stamp = (vectorizeStampSync(png(image)) as StampVectorized).stamp;

    expect(stamp.viewBox.minX, 0);
    expect(stamp.viewBox.width, inInclusiveRange(200, 220));
    expect(stamp.viewBox.height, inInclusiveRange(200, 220));
  });

  test('the detected ink colour fills the stamp, an override replaces it', () {
    final image = paper(300);
    ring(image, 150, 150, 80, img.ColorRgb8(180, 30, 40));

    final detected = vectorizeStampSync(png(image)) as StampVectorized;
    final r = (detected.detectedInk >> 16) & 0xFF;
    expect(r, greaterThan(150));
    expect(detected.stamp.inkColor, detected.detectedInk);

    final black =
        vectorizeStampSync(png(image), inkOverride: 0xFF000000)
            as StampVectorized;
    expect(black.stamp.inkColor, 0xFF000000);
    expect(black.stamp.source, contains('fill="#000000"'));
  });

  test('blank paper is no stamp', () {
    expect(vectorizeStampSync(png(paper(300))), isA<StampNoInk>());
  });

  for (final (width, height) in [
    (1, 1),
    (2, 2),
    (3, 2),
    (400, 2),
    (2, 400),
    (5000, 1),
  ]) {
    test('a $width x $height photo holds no stamp', () {
      // Ink and paper in turn, so there is contrast to look for ink in.
      final image = img.Image(width: width, height: height);
      for (final pixel in image) {
        final level = (pixel.x ~/ 3 + pixel.y).isEven ? 20 : 245;
        pixel.setRgb(level, level, level);
      }

      expect(vectorizeStampSync(png(image)), isA<StampNoInk>());
    });
  }

  test('ruled paper with no stamp is no stamp, and its lines are counted', () {
    final image = paper(400);
    for (var y = 25; y < 400; y += 50) {
      img.fillRect(
        image,
        x1: 0,
        y1: y,
        x2: 399,
        y2: y + 2,
        color: img.ColorRgb8(60, 60, 60),
      );
    }

    final outcome = vectorizeStampSync(png(image));

    expect(outcome, isA<StampNoInk>());
    expect(outcome.paperLines, 8);
    expect(
      vectorizeStampSync(png(image), removePaperLines: false),
      isA<StampVectorized>(),
    );
  });

  test('bytes that are not an image are unreadable', () {
    expect(
      vectorizeStampSync(Uint8List.fromList([1, 2, 3])),
      isA<StampUnreadable>(),
    );
  });

  test('a dense pattern is refused as too complex, never over the cap', () {
    final image = paper(800);
    for (var y = 0; y < 800; y += 6) {
      for (var x = (y ~/ 6).isEven ? 0 : 6; x < 800; x += 12) {
        img.fillRect(
          image,
          x1: x,
          y1: y,
          x2: x + 5,
          y2: y + 5,
          color: img.ColorRgb8(0, 0, 0),
        );
      }
    }

    final outcome = vectorizeStampSync(png(image));

    switch (outcome) {
      case StampVectorized(:final stamp):
        expect(stamp.source.length, lessThanOrEqualTo(StampSvg.maxBytes));
      case StampTooComplex():
        break;
      default:
        fail('expected a stamp under the cap or too complex, got $outcome');
    }
  });

  test('a large photo is scaled down before tracing', () {
    final image = paper(2400);
    ring(image, 1200, 1200, 900, img.ColorRgb8(20, 20, 20));

    final stamp = (vectorizeStampSync(png(image)) as StampVectorized).stamp;

    expect(stamp.viewBox.width, lessThanOrEqualTo(stampMaxDimension));
  });

  test('paper lines are taken out and counted, or kept when asked', () {
    final image = paper(400);
    ring(image, 200, 200, 100, img.ColorRgb8(30, 60, 160));
    for (var y = 25; y < 400; y += 50) {
      img.drawLine(
        image,
        x1: 0,
        y1: y,
        x2: 399,
        y2: y,
        color: img.ColorRgb8(60, 60, 60),
        thickness: 3,
      );
    }

    final removed = vectorizeStampSync(png(image)) as StampVectorized;
    final kept =
        vectorizeStampSync(png(image), removePaperLines: false)
            as StampVectorized;

    expect(removed.paperLines, 8);
    expect(kept.paperLines, 8);
    expect(removed.stamp.viewBox.width, inInclusiveRange(200, 220));
    expect(kept.stamp.viewBox.width, greaterThan(390));
  });
}
