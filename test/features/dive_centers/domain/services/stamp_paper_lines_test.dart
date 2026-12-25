import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:submersion/features/dive_centers/domain/services/stamp_mask.dart';
import 'package:submersion/features/dive_centers/domain/services/stamp_threshold.dart';

final _paperColour = img.ColorRgb8(245, 245, 245);
final _blueInk = img.ColorRgb8(30, 60, 160);
final _printGrey = img.ColorRgb8(60, 60, 60);

img.Image paper(int size) {
  final image = img.Image(width: size, height: size);
  img.fill(image, color: _paperColour);
  return image;
}

/// A ring of ink 20 px wide around the centre. Drawn before any paper
/// lines, so the lines run on through its middle as on real paper.
void ring(img.Image image, {img.Color? ink, int r = 100}) {
  final x = image.width ~/ 2, y = image.height ~/ 2;
  img.fillCircle(image, x: x, y: y, radius: r, color: ink ?? _blueInk);
  img.fillCircle(image, x: x, y: y, radius: r - 20, color: _paperColour);
}

/// Lines [spacing] apart across the whole photo, tilted by [degrees],
/// including those that enter through its top or bottom edge.
void ruled(
  img.Image image, {
  required img.Color colour,
  int spacing = 50,
  double degrees = 0,
  int thickness = 3,
  bool vertical = false,
}) {
  final size = image.width;
  final drift = (math.tan(degrees * math.pi / 180) * size).round();
  final before = drift > 0 ? (drift / spacing).ceil() : 0;
  final after = drift < 0 ? (-drift / spacing).ceil() : 0;
  final first = spacing ~/ 2 - before * spacing;
  for (var at = first; at < size + after * spacing; at += spacing) {
    if (vertical) {
      img.drawLine(
        image,
        x1: at,
        y1: 0,
        x2: at + drift,
        y2: size - 1,
        color: colour,
        thickness: thickness,
      );
    } else {
      img.drawLine(
        image,
        x1: 0,
        y1: at,
        x2: size - 1,
        y2: at + drift,
        color: colour,
        thickness: thickness,
      );
    }
  }
}

/// Lines [spacing] apart across a page that is not quite flat: each rises by
/// [bow] pixels towards the middle of the photo.
void ruledOnBowedPaper(
  img.Image image, {
  required img.Color colour,
  required int spacing,
  required double bow,
  int thickness = 4,
}) {
  final size = image.width;
  for (var at = spacing ~/ 2; at < size + bow; at += spacing) {
    for (var x = 0; x < size; x++) {
      final top = at - (bow * math.sin(math.pi * x / size)).round();
      for (var y = top; y < top + thickness; y++) {
        if (y >= 0 && y < size) image.setPixel(x, y, colour);
      }
    }
  }
}

/// The outline of a rectangle, [thickness] px wide.
void frame(
  img.Image image, {
  required int inset,
  required img.Color colour,
  int thickness = 3,
}) {
  final far = image.width - 1 - inset;
  img.fillRect(
    image,
    x1: inset,
    y1: inset,
    x2: far,
    y2: inset + thickness - 1,
    color: colour,
  );
  img.fillRect(
    image,
    x1: inset,
    y1: far - thickness + 1,
    x2: far,
    y2: far,
    color: colour,
  );
  img.fillRect(
    image,
    x1: inset,
    y1: inset,
    x2: inset + thickness - 1,
    y2: far,
    color: colour,
  );
  img.fillRect(
    image,
    x1: far - thickness + 1,
    y1: inset,
    x2: far,
    y2: far,
    color: colour,
  );
}

/// [image] as a phone would take it: a little soft, grainy and saved as JPEG,
/// so thin ink is mixed with the paper beside it.
img.Image photographed(img.Image image) {
  final random = math.Random(1);
  final soft = img.gaussianBlur(image, radius: 1);
  for (final pixel in soft) {
    final grain = random.nextInt(13) - 6;
    int level(num v) => (v + grain).round().clamp(0, 255);
    pixel.setRgb(level(pixel.r), level(pixel.g), level(pixel.b));
  }
  return img.decodeJpg(img.encodeJpg(soft, quality: 92))!;
}

/// The share of the ink in [photo] that taking the paper lines out removes.
double inkLost(img.Image photo) {
  final kept = readInk(photo, removePaperLines: false)!.mask.inkCount;
  return 1 - readInk(photo)!.mask.inkCount / kept;
}

/// The share of a stamp's ink that is lost when it sits on lined paper: what
/// the photo of [stamp] alone shows and that of the stamp on [page] does not.
double stampLost({
  required void Function(img.Image image) stamp,
  required void Function(img.Image image) page,
}) {
  final alone = paper(1600), lined = paper(1600);
  stamp(alone);
  stamp(lined);
  page(lined);
  final whole = readInk(photographed(alone), removePaperLines: false)!.mask;
  final kept = readInk(photographed(lined))!.mask;
  var lost = 0;
  for (var y = 0; y < whole.height; y++) {
    for (var x = 0; x < whole.width; x++) {
      if (whole.at(x, y) && !kept.at(x, y)) lost++;
    }
  }
  return lost / whole.inkCount;
}

int channel(int colour, int shift) => (colour >> shift) & 0xFF;

/// Ink further than [radius] from the centre: what is left of the lines when
/// the stamp is a ring that size.
int inkOutside(StampMask mask, int radius) {
  final c = mask.width ~/ 2;
  var n = 0;
  for (var y = 0; y < mask.height; y++) {
    for (var x = 0; x < mask.width; x++) {
      final far = (x - c) * (x - c) + (y - c) * (y - c) > radius * radius;
      if (far && mask.at(x, y)) n++;
    }
  }
  return n;
}

void main() {
  group('ruled paper', () {
    test('the lines go, the stamp stays whole where they cross it', () {
      final image = paper(400);
      ring(image);
      ruled(image, colour: _printGrey);

      final ink = readInk(image)!;

      expect(ink.paperLines, greaterThanOrEqualTo(8));
      // Line at y = 125, far from the ring, and at y = 225, inside it.
      expect(ink.mask.at(20, 125), isFalse, reason: 'line on bare paper');
      expect(ink.mask.at(200, 225), isFalse, reason: 'line inside the ring');
      // Where the line at y = 125 crosses the ring's top (y 100 to 120 is
      // ring, 125 is just under it) and the one at y = 175 crosses its side.
      expect(ink.mask.at(110, 175), isTrue, reason: 'ring under a line');
      expect(ink.mask.at(200, 110), isTrue, reason: 'ring next to a line');
      expect(ink.mask.at(105, 200), isTrue, reason: 'ring between lines');
    });

    test('lines in a tilted photo are found too', () {
      final image = paper(400);
      ring(image);
      ruled(image, colour: _printGrey, degrees: 5);

      final ink = readInk(image)!;

      expect(ink.paperLines, greaterThanOrEqualTo(6));
      // The line that starts at y = 25 is at y = 25 + 380 * tan 5° there.
      final y = 25 + (380 * math.tan(5 * math.pi / 180)).round();
      expect(ink.mask.at(380, y), isFalse);
      expect(ink.mask.at(20, 27), isFalse);
      expect(ink.mask.at(110, 200), isTrue, reason: 'the ring');
    });

    test('lines in the ink colour go when they repeat as on ruled paper', () {
      final image = paper(400);
      ring(image);
      ruled(image, colour: _blueInk);

      final ink = readInk(image)!;

      expect(ink.paperLines, greaterThanOrEqualTo(6));
      expect(ink.mask.at(20, 125), isFalse);
      expect(ink.mask.at(105, 200), isTrue, reason: 'the ring');
    });

    test('the ink colour is read from the stamp, not from the lines', () {
      final image = paper(400);
      ring(image);
      ruled(image, colour: img.ColorRgb8(10, 10, 10), spacing: 25);

      final colour = readInk(image)!.colour;

      expect(channel(colour, 0), greaterThan(channel(colour, 16) + 60));
    });
  });

  group('a tilted photo of paper ruled in the ink colour', () {
    for (final (degrees, spacing) in [
      (2.0, 30),
      (4.0, 50),
      (7.0, 50),
      (-4.0, 50),
    ]) {
      test('keeps no line, nor a corner of one, at $degrees degrees', () {
        final image = paper(600);
        ring(image, r: 150);
        ruled(image, colour: _blueInk, spacing: spacing, degrees: degrees);

        final ink = readInk(photographed(image))!;

        expect(inkOutside(ink.mask, 156), 0);
        expect(ink.mask.at(300 - 140, 300), isTrue, reason: 'the ring');
      });
    }

    for (final (degrees, spacing) in [
      (2.0, 36),
      (4.0, 74),
      (7.0, 45),
      (-4.0, 75),
    ]) {
      test('keeps no short stub of one in the very corner, at $degrees '
          'degrees', () {
        // The rules are set so that one meets the side a few pixels from the
        // corner, and so is far shorter than a line is looked for at.
        final image = paper(600);
        ring(image, r: 150);
        ruled(image, colour: _blueInk, spacing: spacing, degrees: degrees);

        final ink = readInk(photographed(image))!;

        expect(inkOutside(ink.mask, 156), 0);
      });
    }

    test('counts a rule that leaves through the bottom as one of the three '
        'that make ruled paper', () {
      final image = paper(600);
      ring(image, r: 150);
      ruled(image, colour: _blueInk, spacing: 204, degrees: 9);

      final ink = readInk(photographed(image))!;

      expect(ink.paperLines, 3);
      expect(inkOutside(ink.mask, 156), 0);
    });

    test('loses the down lines of squared paper too', () {
      final image = paper(600);
      ring(image, r: 150);
      ruled(image, colour: _blueInk, degrees: 4);
      ruled(image, colour: _blueInk, degrees: -4, vertical: true);

      final ink = readInk(photographed(image))!;

      expect(inkOutside(ink.mask, 156), 0);
      expect(ink.mask.at(300 - 140, 300), isTrue, reason: 'the ring');
    });

    test("keeps the stamp's own line, which stops short of the edges", () {
      final image = paper(600);
      ring(image, r: 150);
      ruled(image, colour: _blueInk, spacing: 100, degrees: 4);
      // Halfway between two rules and along them, as when the diver lined the
      // stamp up with the page.
      final slope = math.tan(4 * math.pi / 180);
      int y(int x) => (500 + slope * x).round();
      img.drawLine(
        image,
        x1: 100,
        y1: y(100),
        x2: 500,
        y2: y(500),
        color: _blueInk,
        thickness: 3,
      );

      final ink = readInk(photographed(image))!;

      expect(ink.mask.at(150, y(150)), isTrue);
      expect(ink.mask.at(450, y(450)), isTrue);
    });
  });

  group('finely ruled paper', () {
    // As millimetre paper photographed close: rules nearer to each other than
    // the thickest line looked for, and more of them than 60.
    for (final (spacing, count, what) in [
      (10, 80, 'rules closer than a line may be thick'),
      (12, 66, 'more than 60 rules'),
    ]) {
      for (final degrees in [0.0, 2.0]) {
        test('loses $what, at $degrees degrees', () {
          final image = paper(800);
          ring(image, r: 250);
          ruled(
            image,
            colour: _blueInk,
            spacing: spacing,
            degrees: degrees,
            thickness: 2,
          );

          final ink = readInk(photographed(image))!;

          expect(ink.paperLines, greaterThanOrEqualTo(count));
          expect(inkOutside(ink.mask, 256), 0);
          expect(ink.mask.at(400 - 240, 400), isTrue, reason: 'the ring');
        });
      }

      test('loses $what, both ways on squared paper', () {
        final image = paper(800);
        ring(image, r: 250);
        ruled(image, colour: _printGrey, spacing: spacing, thickness: 2);
        ruled(
          image,
          colour: _printGrey,
          spacing: spacing,
          thickness: 2,
          vertical: true,
        );

        final ink = readInk(photographed(image))!;

        expect(ink.paperLines, greaterThanOrEqualTo(2 * count));
        expect(inkOutside(ink.mask, 256), 0);
        expect(ink.mask.at(400 - 240, 400), isTrue, reason: 'the ring');
      });
    }
  });

  group('a page that is not quite flat', () {
    // As a logbook lies open: the rules bow by a few pixels, more than a line
    // is looked for beside a straight one.
    for (final (colour, what) in [
      (_blueInk, "the ink's colour"),
      (_printGrey, 'another colour'),
    ]) {
      for (final bow in [10.0, 20.0]) {
        test('loses its rules in $what up to the edges, bowed by $bow px', () {
          final image = paper(1600);
          ring(image, r: 450);
          ruledOnBowedPaper(image, colour: colour, spacing: 90, bow: bow);

          final ink = readInk(photographed(image))!;

          expect(ink.paperLines, greaterThanOrEqualTo(18));
          expect(inkOutside(ink.mask, 456), 0);
          expect(ink.mask.at(800 - 440, 800), isTrue, reason: 'the ring');
        });
      }
    }
  });

  test(
    'close rules on bowed paper are each followed, not one into the next',
    () {
      // Beside a rule lies the next one, near enough to be taken for it
      // where the page rises.
      final image = paper(800);
      ring(image, r: 250);
      ruledOnBowedPaper(
        image,
        colour: _blueInk,
        spacing: 16,
        bow: 10,
        thickness: 2,
      );

      final photo = photographed(image);
      final ink = readInk(photo)!;
      final drawn = readInk(photo, removePaperLines: false)!;

      expect(ink.paperLines, greaterThanOrEqualTo(45));
      expect(
        inkOutside(ink.mask, 256),
        lessThan(0.1 * inkOutside(drawn.mask, 256)),
      );
      expect(ink.mask.at(400 - 240, 400), isTrue, reason: 'the ring');
    },
  );

  test('grid paper loses both its across and its down lines', () {
    final image = paper(400);
    final gridBlue = img.ColorRgb8(70, 90, 170);
    ring(image, ink: img.ColorRgb8(25, 25, 25));
    ruled(image, colour: gridBlue, spacing: 40);
    ruled(image, colour: gridBlue, spacing: 40, vertical: true);

    final ink = readInk(image)!;

    expect(ink.paperLines, greaterThanOrEqualTo(12));
    expect(ink.mask.at(20, 100), isFalse, reason: 'across');
    expect(ink.mask.at(100, 20), isFalse, reason: 'down');
    expect(ink.mask.at(200, 110), isTrue, reason: 'the ring');
  });

  test('a margin line in another colour goes', () {
    final image = paper(400);
    img.drawLine(
      image,
      x1: 40,
      y1: 0,
      x2: 40,
      y2: 399,
      color: img.ColorRgb8(210, 50, 50),
      thickness: 3,
    );
    ring(image);

    final ink = readInk(image)!;

    expect(ink.paperLines, 1);
    expect(ink.mask.at(40, 200), isFalse);
    expect(ink.mask.at(105, 200), isTrue);
  });

  test('a printed frame in another colour goes', () {
    final image = paper(400);
    frame(image, inset: 30, colour: _printGrey);
    ring(image);

    final ink = readInk(image)!;

    expect(ink.paperLines, 4);
    expect(ink.mask.at(31, 200), isFalse, reason: 'left side');
    expect(ink.mask.at(200, 31), isFalse, reason: 'top side');
    expect(ink.mask.at(105, 200), isTrue);
  });

  test("a stamp's own frame, in its ink, stays", () {
    final image = paper(400);
    frame(image, inset: 50, colour: _blueInk, thickness: 4);
    ring(image, r: 90);

    final ink = readInk(image)!;

    expect(ink.paperLines, 0);
    expect(ink.mask.at(51, 200), isTrue);
    expect(ink.mask.at(200, 51), isTrue);
  });

  group('a stamp of nothing but thin strokes keeps them on grey lines', () {
    // Hardly any of its ink lies outside a thin stroke, apart from where it
    // crosses the lines, and that is not the stamp's colour. No line of the
    // page runs along one of the stamp's: the two would be one line then.
    void write(img.Image image, String text, int y) => img.drawString(
      image,
      text,
      font: img.arial48,
      x: 480,
      y: y,
      color: _blueInk,
    );

    // On the page that is far from flat, pieces of the rules are not found and
    // so stay in the photo, but they are not the stamp's ink either.
    for (final (bow, spacing, page) in [
      (15.0, 80, 'not quite flat'),
      (70.0, 90, 'far from flat'),
    ]) {
      test('a framed address, on ruled paper that is $page', () {
        final lost = stampLost(
          stamp: (image) {
            write(image, 'BLUE REEF DIVERS', 560);
            write(image, 'marina road 7 dahab', 670);
            write(image, 'tel 069 364 0000', 780);
            write(image, 'www.bluereef.example', 890);
            for (var k = 0; k < 5; k++) {
              img.drawRect(
                image,
                x1: 420 + k,
                y1: 460 + k,
                x2: 1180 - k,
                y2: 1024 - k,
                color: _blueInk,
              );
            }
          },
          page: (image) => ruledOnBowedPaper(
            image,
            colour: _printGrey,
            spacing: spacing,
            bow: bow,
          ),
        );

        expect(lost, lessThan(0.1));
      });
    }

    test('lines to write on, on squared paper', () {
      final lost = stampLost(
        stamp: (image) {
          write(image, 'DATE   SIGNATURE   DEPTH', 500);
          for (var y = 440; y < 1200; y += 150) {
            img.fillRect(
              image,
              x1: 300,
              y1: y,
              x2: 1300,
              y2: y + 4,
              color: _blueInk,
            );
          }
        },
        page: (image) {
          for (final down in [false, true]) {
            ruled(
              image,
              colour: _printGrey,
              spacing: 50,
              thickness: 4,
              vertical: down,
            );
          }
        },
      );

      expect(lost, lessThan(0.05));
    });
  });

  group('a photographed stamp on blank paper keeps all its ink', () {
    test('a thin frame, washed out by the paper beside it', () {
      final image = paper(1000);
      frame(image, inset: 40, colour: _blueInk, thickness: 4);
      ring(image, r: 200);

      final photo = photographed(image);

      expect(readInk(photo)!.paperLines, 0);
      expect(inkLost(photo), 0);
    });

    test('a frame with a divider, cropped close', () {
      final image = paper(1000);
      final black = img.ColorRgb8(35, 35, 38);
      frame(image, inset: 12, colour: black, thickness: 6);
      img.fillRect(image, x1: 12, y1: 700, x2: 987, y2: 705, color: black);
      ring(image, ink: black, r: 150);

      final photo = photographed(image);

      expect(readInk(photo)!.paperLines, 0);
      expect(inkLost(photo), 0);
    });

    for (final inset in [2, 6, 14]) {
      test('a box with a divider, cropped $inset px away', () {
        // The box's top, its bottom and the divider all end near both sides
        // of the photo, as three rules do, but none gets to its very edge.
        final image = paper(1600);
        frame(image, inset: inset, colour: _blueInk, thickness: 4);
        img.fillRect(
          image,
          x1: inset,
          y1: 1100,
          x2: 1599 - inset,
          y2: 1103,
          color: _blueInk,
        );
        ring(image, r: 260);

        final photo = photographed(image);

        expect(readInk(photo)!.paperLines, 0);
        expect(inkLost(photo), 0);
      });
    }

    for (final (borders, what) in [(2, 'double'), (3, 'triple')]) {
      test('a $what border, cropped close', () {
        // Every side of every border runs from edge to edge of the photo, as
        // rules do, but those of one side lie no further apart than one thick
        // line.
        final image = paper(1600);
        for (var k = 0; k < borders; k++) {
          frame(image, inset: 2 + 6 * k, colour: _blueInk);
        }
        ring(image, r: 480);

        final photo = photographed(image);

        expect(readInk(photo)!.paperLines, 0);
        expect(inkLost(photo), 0);
      });
    }

    test('a double border on a wide stamp, cropped close', () {
      // The photo is a quarter as high as it is wide, so a line may be far
      // less thick than its ends may stop short of the sides.
      final image = img.Image(width: 1600, height: 400);
      img.fill(image, color: _paperColour);
      for (final inset in [2, 14]) {
        for (var k = inset; k < inset + 3; k++) {
          img.drawRect(
            image,
            x1: k,
            y1: k,
            x2: 1599 - k,
            y2: 399 - k,
            color: _blueInk,
          );
        }
      }
      ring(image);

      final photo = photographed(image);

      expect(readInk(photo)!.paperLines, 0);
      expect(inkLost(photo), 0);
    });

    test('rows of small letters', () {
      final image = paper(800);
      for (final (row, text) in [
        'www.bluereef.example  open',
        'info@bluereef.example  sun',
        'marina road seven  dahab',
        'south sinai  reef and wreck',
      ].indexed) {
        img.drawString(
          image,
          text,
          font: img.arial48,
          x: 20,
          y: 120 + row * 130,
          color: _blueInk,
        );
      }

      final photo = photographed(image);

      expect(readInk(photo)!.paperLines, 0);
      expect(inkLost(photo), 0);
    });
  });

  test('pale printed lines go too, though the photo washes them out', () {
    final image = paper(1000);
    ring(image, r: 300);
    ruled(image, colour: img.ColorRgb8(140, 140, 140), spacing: 100);

    final ink = readInk(photographed(image))!;

    expect(ink.paperLines, greaterThanOrEqualTo(9));
    expect(ink.mask.at(20, 151), isFalse);
  });

  test('a single line across the photo in the ink colour stays', () {
    final image = paper(400);
    img.drawLine(
      image,
      x1: 0,
      y1: 330,
      x2: 399,
      y2: 330,
      color: _blueInk,
      thickness: 3,
    );
    ring(image);

    final ink = readInk(image)!;

    expect(ink.paperLines, 0);
    expect(ink.mask.at(20, 330), isTrue);
  });

  test('a slanted line off two edges in the ink colour stays on blank '
      'paper', () {
    final image = paper(600);
    ring(image, r: 150);
    img.drawLine(
      image,
      x1: 200,
      y1: 0,
      x2: 599,
      y2: 28,
      color: _blueInk,
      thickness: 3,
    );

    final ink = readInk(photographed(image))!;

    expect(ink.paperLines, 0);
    expect(ink.mask.at(400, 14), isTrue);
  });

  test('thick bars are part of the stamp, not paper lines', () {
    final image = paper(400);
    img.fillRect(image, x1: 20, y1: 40, x2: 380, y2: 60, color: _blueInk);
    img.fillRect(image, x1: 20, y1: 40, x2: 40, y2: 380, color: _blueInk);
    ruled(image, colour: _printGrey, spacing: 100);

    final ink = readInk(image)!;

    expect(ink.mask.at(200, 50), isTrue);
    expect(ink.mask.at(30, 200), isTrue);
    expect(ink.mask.at(200, 150), isFalse, reason: 'a paper line');
  });

  test('with removal off the lines stay, and are still counted', () {
    final image = paper(400);
    ring(image);
    ruled(image, colour: _printGrey);

    final ink = readInk(image, removePaperLines: false)!;

    expect(ink.paperLines, greaterThanOrEqualTo(8));
    expect(ink.mask.at(20, 125), isTrue);
  });

  test('plain paper has no paper lines', () {
    final image = paper(400);
    ring(image);

    expect(readInk(image)!.paperLines, 0);
  });

  test('a photographed stamp on ruled paper', () {
    // A crop of a real light blue stamp on a logbook page with black lines,
    // slightly tilted, one of them running along the stamp's top bar.
    final photo = img.decodeJpg(
      File(
        p.join('test', 'fixtures', 'stamps', 'ruled_paper_wing.jpg'),
      ).readAsBytesSync(),
    )!;

    final ink = readInk(photo)!;

    expect(ink.paperLines, 3);
    for (final (x, y) in [(470, 77), (470, 215), (470, 354), (10, 86)]) {
      expect(ink.mask.at(x, y), isFalse, reason: 'line at $x, $y');
    }
    for (final (x, y) in [(50, 224), (350, 217), (90, 361), (240, 358)]) {
      expect(ink.mask.at(x, y), isTrue, reason: 'stamp across line at $x, $y');
    }
    expect(ink.mask.at(100, 93), isTrue, reason: "the stamp's top bar");
    expect(ink.mask.at(300, 178), isTrue, reason: 'a feather');
    expect(channel(ink.colour, 0), greaterThan(channel(ink.colour, 16) + 60));
  });
}
