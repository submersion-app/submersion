import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/features/dive_centers/domain/services/stamp_mask.dart';
import 'package:submersion/features/dive_centers/domain/services/stamp_threshold.dart';

img.Image paper(int size, {int level = 245}) {
  final image = img.Image(width: size, height: size);
  img.fill(image, color: img.ColorRgb8(level, level, level));
  return image;
}

void ring(img.Image image, {required img.Color ink, int r = 80}) {
  final c = image.width ~/ 2;
  img.fillCircle(image, x: c, y: c, radius: r, color: ink);
  final bg = image.getPixel(0, 0);
  img.fillCircle(
    image,
    x: c,
    y: c,
    radius: r - 20,
    color: img.ColorRgb8(bg.r.toInt(), bg.g.toInt(), bg.b.toInt()),
  );
}

void expectColour(int colour, int r, int g, int b, {int tolerance = 12}) {
  expect(((colour >> 16) & 0xFF) - r, inInclusiveRange(-tolerance, tolerance));
  expect(((colour >> 8) & 0xFF) - g, inInclusiveRange(-tolerance, tolerance));
  expect((colour & 0xFF) - b, inInclusiveRange(-tolerance, tolerance));
}

int countInk(StampMask mask) {
  var n = 0;
  for (var y = 0; y < mask.height; y++) {
    for (var x = 0; x < mask.width; x++) {
      if (mask.at(x, y)) n++;
    }
  }
  return n;
}

void main() {
  test('a dark ring on paper becomes ink, the paper does not', () {
    final image = paper(200);
    ring(image, ink: img.ColorRgb8(30, 30, 30));

    final mask = readInk(image)!.mask;

    expect(mask.at(100, 100 - 70), isTrue, reason: 'on the ring');
    expect(mask.at(100, 100), isFalse, reason: 'inside the ring');
    expect(mask.at(2, 2), isFalse, reason: 'the paper');
  });

  test('uneven light: the ring is found from the dark side to the light', () {
    final image = img.Image(width: 300, height: 300);
    for (var x = 0; x < 300; x++) {
      final level = 120 + (130 * x ~/ 300);
      img.drawLine(
        image,
        x1: x,
        y1: 0,
        x2: x,
        y2: 299,
        color: img.ColorRgb8(level, level, level),
      );
    }
    img.fillCircle(
      image,
      x: 150,
      y: 150,
      radius: 110,
      color: img.ColorRgb8(40, 40, 40),
    );
    img.fillCircle(
      image,
      x: 150,
      y: 150,
      radius: 90,
      color: img.ColorRgb8(200, 200, 200),
    );
    // Repaint the inside with the gradient so only the ring is dark.
    for (var x = 61; x < 240; x++) {
      final level = 120 + (130 * x ~/ 300);
      for (var y = 61; y < 240; y++) {
        final dx = x - 150, dy = y - 150;
        if (dx * dx + dy * dy < 89 * 89) {
          image.setPixelRgb(x, y, level, level, level);
        }
      }
    }

    final mask = readInk(image)!.mask;

    expect(mask.at(150 - 100, 150), isTrue, reason: 'ring on the dark side');
    expect(mask.at(150 + 100, 150), isTrue, reason: 'ring on the light side');
    expect(mask.at(5, 150), isFalse, reason: 'dark paper is not ink');
    expect(mask.at(120, 150), isFalse, reason: 'inside, dark side');
  });

  test('blank paper has no ink', () {
    final image = paper(200);
    for (var i = 0; i < 400; i++) {
      image.setPixelRgb((i * 37) % 200, (i * 91) % 200, 238, 238, 238);
    }
    expect(readInk(image), isNull);
  });

  test('a nearly black photo has no ink', () {
    expect(readInk(paper(200, level: 12)), isNull);
  });

  test('a solid stamp that fills its crop is ink, its letters are paper', () {
    final image = paper(400);
    final ink = img.ColorRgb8(30, 60, 160);
    // A block with a 5 % margin and two white bars for the lettering: about
    // four fifths of the photo is ink.
    img.fillRect(image, x1: 20, y1: 20, x2: 380, y2: 380, color: ink);
    final letters = image.getPixel(0, 0);
    img.fillRect(image, x1: 100, y1: 150, x2: 300, y2: 175, color: letters);
    img.fillRect(image, x1: 100, y1: 220, x2: 300, y2: 245, color: letters);

    final found = readInk(image);

    expect(found, isNotNull);
    expect(found!.mask.at(200, 60), isTrue, reason: 'the block');
    expect(found.mask.at(200, 162), isFalse, reason: 'the letters');
    expect(found.mask.at(5, 200), isFalse, reason: 'the paper');
    expectColour(found.colour, 30, 60, 160);
  });

  test('a solid stamp cropped close has no holes beside its letters', () {
    final image = paper(600);
    final ink = img.ColorRgb8(35, 60, 150);
    img.fillRect(image, x1: 9, y1: 9, x2: 591, y2: 591, color: ink);
    for (final (y, line) in [(200, 'Blue Reef'), (330, 'Dahab')]) {
      img.drawString(
        image,
        line,
        font: img.arial48,
        x: 150,
        y: y,
        color: img.ColorRgb8(245, 245, 245),
      );
    }

    final mask = readInk(image)!.mask;

    // The letters' soft edges may fall either way, so ink is looked at from
    // two pixels off them, and most of their own pixels must be paper.
    bool isSolidInk(int x, int y) {
      for (var dy = -2; dy <= 2; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          if (image.getPixel(x + dx, y + dy).r != 35) return false;
        }
      }
      return true;
    }

    var holes = 0, letters = 0, lettersKept = 0;
    for (var y = 12; y < 588; y++) {
      for (var x = 12; x < 588; x++) {
        if (isSolidInk(x, y) && !mask.at(x, y)) holes++;
        if (image.getPixel(x, y).r != 245) continue;
        letters++;
        if (!mask.at(x, y)) lettersKept++;
      }
    }
    expect(holes, 0);
    expect(lettersKept, greaterThan(0.9 * letters));
  });

  test('a bold white letter deep in a solid stamp keeps its shape', () {
    // It fills enough of its surroundings to be seen as paper, among nothing
    // but ink.
    final image = paper(600);
    img.fillRect(
      image,
      x1: 9,
      y1: 9,
      x2: 591,
      y2: 591,
      color: img.ColorRgb8(35, 60, 150),
    );
    img.fillRect(
      image,
      x1: 155,
      y1: 205,
      x2: 175,
      y2: 245,
      color: img.ColorRgb8(245, 245, 245),
    );

    final mask = readInk(image)!.mask;

    expect(mask.at(165, 225), isFalse, reason: 'the letter');
    for (final (x, y) in [(150, 225), (180, 225), (165, 200), (165, 250)]) {
      expect(mask.at(x, y), isTrue, reason: 'ink beside it at $x, $y');
    }
    expectColour(readInk(image)!.colour, 35, 60, 150);
  });

  test(
    'specks smaller than the area limit are dropped, small holes filled',
    () {
      final image = paper(200);
      ring(image, ink: img.ColorRgb8(30, 30, 30));
      image.setPixelRgb(5, 5, 0, 0, 0);
      image.setPixelRgb(6, 5, 0, 0, 0);
      // A pinhole in the ring.
      image.setPixelRgb(100, 100 - 70, 245, 245, 245);

      final mask = readInk(image)!.mask;

      expect(mask.at(5, 5), isFalse);
      expect(mask.at(100, 100 - 70), isTrue);
    },
  );

  group('a mark the size of a full stop in small print', () {
    img.Image lettering() {
      final image = paper(1000);
      final ink = img.ColorRgb8(30, 60, 160);
      ring(image, ink: ink, r: 200);
      img.fillRect(image, x1: 40, y1: 900, x2: 100, y2: 930, color: ink);
      return image;
    }

    void mark(img.Image image, int x, int y, img.Color colour) =>
        img.fillRect(image, x1: x, y1: y, x2: x + 3, y2: y + 3, color: colour);

    test('stays when it is as dark as the ink and beside lettering', () {
      final image = lettering();
      mark(image, 106, 927, img.ColorRgb8(30, 60, 160));

      expect(readInk(image)!.mask.at(107, 928), isTrue);
    });

    test('goes when it is alone on the paper', () {
      final image = lettering();
      mark(image, 500, 900, img.ColorRgb8(30, 60, 160));

      expect(readInk(image)!.mask.at(501, 901), isFalse);
    });

    test('goes when it is paler than the ink, as dirt is', () {
      final image = lettering();
      mark(image, 106, 927, img.ColorRgb8(120, 130, 160));

      final bold = readInk(image, inkAdjust: 1)!.mask;
      expect(bold.at(107, 928), isFalse);
    });
  });

  test('a bolder setting takes in more ink, a lighter one less', () {
    final image = paper(200);
    img.fillRect(
      image,
      x1: 20,
      y1: 20,
      x2: 60,
      y2: 180,
      color: img.ColorRgb8(40, 40, 40),
    );
    img.fillRect(
      image,
      x1: 80,
      y1: 20,
      x2: 120,
      y2: 180,
      color: img.ColorRgb8(130, 130, 130),
    );
    img.fillRect(
      image,
      x1: 140,
      y1: 20,
      x2: 180,
      y2: 180,
      color: img.ColorRgb8(190, 190, 190),
    );

    final lighter = countInk(readInk(image, inkAdjust: -1)!.mask);
    final middle = countInk(readInk(image)!.mask);
    final bolder = countInk(readInk(image, inkAdjust: 1)!.mask);

    expect(lighter, lessThanOrEqualTo(middle));
    expect(middle, lessThanOrEqualTo(bolder));
    expect(lighter, lessThan(bolder));
  });

  test('the ink colour of a blue stamp is blue', () {
    final image = paper(200);
    ring(image, ink: img.ColorRgb8(30, 60, 160));

    expectColour(readInk(image)!.colour, 30, 60, 160);
  });

  test('soft edges do not wash the ink colour out', () {
    final image = paper(200);
    ring(image, ink: img.ColorRgb8(30, 60, 160));
    final soft = img.gaussianBlur(image, radius: 3);

    expectColour(readInk(soft)!.colour, 30, 60, 160, tolerance: 20);
  });

  test('dim light does not darken the ink colour', () {
    // The whole photo at 70 % light: paper 172, the ink 70 % of itself.
    final image = paper(200, level: 172);
    ring(image, ink: img.ColorRgb8(21, 42, 112));

    // Paper-relative, the ink is what 30, 60, 160 is on 245 paper.
    expectColour(readInk(image)!.colour, 30, 60, 160, tolerance: 20);
  });

  test('a faint tinted ink is found by its colour, not its brightness', () {
    // Glare washes a light blue stamp out to nearly the paper's brightness;
    // its red is a little darker, its blue a little lighter than the paper.
    final image = paper(300, level: 215);
    ring(image, ink: img.ColorRgb8(185, 210, 240), r: 100);
    img.fillRect(
      image,
      x1: 120,
      y1: 140,
      x2: 180,
      y2: 160,
      color: img.ColorRgb8(90, 145, 200),
    );

    final ink = readInk(image)!;

    for (final (x, y) in [(150, 60), (150, 240), (60, 150), (240, 150)]) {
      expect(ink.mask.at(x, y), isTrue, reason: 'faint ring at $x, $y');
    }
    expect(ink.mask.at(150, 150), isTrue, reason: 'the stronger bar');
    expect(ink.mask.at(150, 110), isFalse, reason: 'inside the ring');
    expect(ink.mask.at(5, 5), isFalse, reason: 'the paper');
  });

  test('glare on the paper is not ink', () {
    final image = paper(300, level: 200);
    img.fillCircle(
      image,
      x: 70,
      y: 70,
      radius: 40,
      color: img.ColorRgb8(255, 255, 255),
    );
    ring(image, ink: img.ColorRgb8(30, 60, 160), r: 60);

    final mask = readInk(image)!.mask;

    expect(mask.at(70, 70), isFalse, reason: 'the glare');
    expect(mask.at(150, 150 - 50), isTrue, reason: 'the ring');
  });

  test('paper darkening steeply towards an edge stays paper', () {
    // Paper curving away from the light: flat, then falling off fast.
    final image = paper(400, level: 210);
    for (var x = 280; x < 400; x++) {
      final level = 210 - (100 * (x - 280) ~/ 120);
      img.drawLine(
        image,
        x1: x,
        y1: 0,
        x2: x,
        y2: 399,
        color: img.ColorRgb8(level, level, level),
      );
    }
    // A light stamp, so the split between ink and paper sits high.
    final c = img.ColorRgb8(110, 160, 210);
    img.fillCircle(image, x: 150, y: 200, radius: 80, color: c);
    img.fillCircle(
      image,
      x: 150,
      y: 200,
      radius: 60,
      color: img.ColorRgb8(210, 210, 210),
    );

    final mask = readInk(image)!.mask;

    for (var x = 280; x < 400; x += 10) {
      for (final y in [20, 200, 380]) {
        expect(mask.at(x, y), isFalse, reason: 'paper at $x, $y');
      }
    }
    expect(mask.at(150, 200 - 70), isTrue, reason: 'the ring');
  });
}
