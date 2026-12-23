import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:submersion_transcoder/submersion_transcoder.dart';

/// The overlay pictures the Linux encoder hands ffmpeg (issues #3606,
/// #5143).
void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('linux_overlay');
    addTearDown(() => dir.delete(recursive: true));
  });

  /// A [width] by [height] sprite, its right half [right] when given.
  OverlaySprite sprite(
    int id,
    img.Color left, {
    img.Color? right,
    int width = 8,
    int height = 8,
  }) {
    final image = img.Image(width: width, height: height, numChannels: 4);
    for (final pixel in image) {
      final c = right != null && pixel.x >= width ~/ 2 ? right : left;
      pixel.setRgba(c.r, c.g, c.b, c.a);
    }
    final file = File(p.join(dir.path, '$id.png'))
      ..writeAsBytesSync(img.encodePng(image));
    return OverlaySprite(id: id, path: file.path, width: width, height: height);
  }

  OverlayPlacement placed(
    int id,
    Map<int, OverlayRect> keys, {
    int startMs = 0,
    int endMs = 10000,
  }) => OverlayPlacement(
    spriteId: id,
    startMs: startMs,
    endMs: endMs,
    keys: [for (final e in keys.entries) OverlayKeyframe(e.key, e.value)],
  );

  final white = img.ColorRgba8(255, 255, 255, 255);
  final black = img.ColorRgba8(0, 0, 0, 255);
  final red = img.ColorRgba8(255, 0, 0, 255);
  final halfBlue = img.ColorRgba8(0, 0, 255, 128);

  /// The pixel of the displayed frame at ([x], [y]).
  List<int> pixel(LinuxOverlayCanvas canvas, int x, int y) {
    final at =
        ((y - canvas.area.top) * canvas.area.width + x - canvas.area.left) * 4;
    return canvas.pixels.sublist(at, at + 4);
  }

  LinuxOverlayCanvas canvasOf(OverlayTimeline overlay) => LinuxOverlayCanvas(
    overlay,
    overlayAreaOf(overlay, width: 100, height: 60)!,
  );

  test('the area is what the overlay ever covers, even and in the frame', () {
    final overlay = OverlayTimeline(
      sprites: const [],
      placements: [
        placed(1, {
          0: const OverlayRect(11, 7, 8, 8),
          1000: const OverlayRect(31, 7, 8, 8),
        }),
      ],
    );
    expect(overlayAreaOf(overlay, width: 100, height: 60), (
      left: 10,
      top: 6,
      width: 30,
      height: 10,
    ));
    expect(overlayAreaOf(overlay, width: 24, height: 60)!.width, 14);
    // An odd frame leaves its last column out rather than overrun it.
    expect(overlayAreaOf(overlay, width: 25, height: 60)!.width, 14);
  });

  test('an overlay is brought from displayed to stored pixels', () {
    final overlay = OverlayTimeline(
      sprites: [sprite(1, white)],
      placements: [
        placed(
          1,
          {
            0: const OverlayRect(1500, 100, 400, 200),
            500: const OverlayRect(0, 100, 400, 200),
          },
          startMs: 10,
          endMs: 900,
        ),
      ],
    );
    const shown = (width: 1920, height: 1080);
    final fitted = overlayFittedTo(overlay, shown, (width: 1440, height: 1080));
    expect(fitted.sprites, overlay.sprites);
    final placement = fitted.placements.single;
    expect((placement.startMs, placement.endMs), (10, 900));
    expect(placement.keys.map((k) => k.rect), const [
      OverlayRect(1125, 100, 300, 200),
      OverlayRect(0, 100, 300, 200),
    ]);
    // A pixel left out to make a side even is not a stretch.
    expect(
      overlayFittedTo(overlay, shown, (width: 1918, height: 1080)),
      same(overlay),
    );
  });

  test('an overlay outside the frame, or of nothing, has no area', () {
    for (final placements in [
      <OverlayPlacement>[],
      [
        placed(1, {0: const OverlayRect(200, 7, 8, 8)}),
      ],
      [
        placed(1, {0: const OverlayRect(5, 7, 0, 8)}),
      ],
      [
        placed(1, {0: const OverlayRect(5, 7, 8, 8)}, startMs: 5, endMs: 5),
      ],
    ]) {
      final overlay = OverlayTimeline(
        sprites: const [],
        placements: placements,
      );
      expect(overlayAreaOf(overlay, width: 100, height: 60), isNull);
    }
  });

  test('a sprite is drawn as it is at its place, and nowhere else', () {
    final canvas = canvasOf(
      OverlayTimeline(
        sprites: [sprite(1, white, right: black)],
        placements: [
          placed(1, {0: const OverlayRect(11, 7, 8, 8)}),
        ],
      ),
    );
    expect(canvas.drawAt(0), isTrue);
    expect(pixel(canvas, 11, 7), [255, 255, 255, 255]);
    expect(pixel(canvas, 18, 14), [0, 0, 0, 255]);
    expect(pixel(canvas, 10, 7), [0, 0, 0, 0]);
    expect(pixel(canvas, 19, 14), [0, 0, 0, 0]);
  });

  test('it is drawn only while shown, and redrawn only on a change', () {
    final canvas = canvasOf(
      OverlayTimeline(
        sprites: [sprite(1, red)],
        placements: [
          placed(
            1,
            {0: const OverlayRect(10, 6, 8, 8)},
            startMs: 1000,
            endMs: 2000,
          ),
        ],
      ),
    );
    expect(canvas.drawAt(999), isFalse);
    expect(canvas.drawAt(1000), isTrue);
    expect(canvas.drawAt(1500), isFalse);
    expect(pixel(canvas, 12, 8), [255, 0, 0, 255]);
    expect(canvas.drawAt(2000), isTrue);
    expect(canvas.pixels, everyElement(0));
  });

  test('a moving sprite is where its keys put it, and leaves no trail', () {
    final canvas = canvasOf(
      OverlayTimeline(
        sprites: [sprite(1, red)],
        placements: [
          placed(1, {
            0: const OverlayRect(0, 0, 8, 8),
            1000: const OverlayRect(40, 0, 8, 8),
          }),
        ],
      ),
    );
    canvas.drawAt(0);
    expect(pixel(canvas, 2, 2), [255, 0, 0, 255]);
    canvas.drawAt(500);
    expect(pixel(canvas, 2, 2), [0, 0, 0, 0]);
    expect(pixel(canvas, 20, 2), [255, 0, 0, 255]);
    expect(pixel(canvas, 27, 2), [255, 0, 0, 255]);
  });

  test('a sprite stretches to its rect', () {
    final canvas = canvasOf(
      OverlayTimeline(
        sprites: [sprite(1, red, width: 2, height: 2)],
        placements: [
          placed(1, {0: const OverlayRect(4, 4, 2, 40)}),
        ],
      ),
    );
    canvas.drawAt(0);
    expect(pixel(canvas, 4, 4), [255, 0, 0, 255]);
    expect(pixel(canvas, 5, 43), [255, 0, 0, 255]);
    expect(canvas.area.height, 40);
  });

  test('a half-clear sprite keeps its colour, and tints what is under it', () {
    final canvas = canvasOf(
      OverlayTimeline(
        sprites: [sprite(1, red), sprite(2, halfBlue)],
        placements: [
          placed(1, {0: const OverlayRect(0, 0, 8, 8)}),
          placed(2, {0: const OverlayRect(4, 0, 8, 8)}),
        ],
      ),
    );
    canvas.drawAt(0);
    expect(pixel(canvas, 10, 4), [0, 0, 255, 128]);
    final both = pixel(canvas, 6, 4);
    expect(both[0], closeTo(127, 1));
    expect(both[2], closeTo(128, 1));
    expect(both[3], 255);
  });

  test('a picture without alpha is solid', () {
    final image = img.Image(width: 8, height: 8)..clear(red);
    final file = File(p.join(dir.path, 'rgb.png'))
      ..writeAsBytesSync(img.encodePng(image));
    final canvas = canvasOf(
      OverlayTimeline(
        sprites: [OverlaySprite(id: 1, path: file.path, width: 8, height: 8)],
        placements: [
          placed(1, {0: const OverlayRect(0, 0, 8, 8)}),
        ],
      ),
    );
    canvas.drawAt(0);
    expect(pixel(canvas, 4, 4), [255, 0, 0, 255]);
  });

  group('streamed', () {
    OverlayTimeline steady() => OverlayTimeline(
      sprites: [sprite(1, red), sprite(2, white)],
      placements: [
        placed(1, {0: const OverlayRect(0, 0, 8, 8)}, endMs: 1000),
        placed(2, {0: const OverlayRect(0, 0, 8, 8)}, startMs: 1000),
      ],
    );
    const area = (left: 0, top: 0, width: 8, height: 8);

    test('ten a second when still, thirty when anything moves', () {
      expect(linuxOverlayRate(steady()), 10);
      expect(
        linuxOverlayRate(
          OverlayTimeline(
            sprites: const [],
            placements: [
              placed(1, {
                0: const OverlayRect(0, 0, 8, 8),
                500: const OverlayRect(1, 0, 8, 8),
              }),
            ],
          ),
        ),
        30,
      );
    });

    test('every picture of the clip, changing on the second', () async {
      final frames = await linuxOverlayFrames(
        steady(),
        area,
        endMs: 2000,
      ).toList();
      expect(frames, hasLength(21));
      expect(frames.map((f) => f.length).toSet(), {8 * 8 * 4});
      expect(frames[9].sublist(0, 4), [255, 0, 0, 255]);
      expect(frames[10].sublist(0, 4), [255, 255, 255, 255]);
    });

    test('a reader that stops early ends it', () async {
      final frames = await linuxOverlayFrames(
        steady(),
        area,
        endMs: 3600000,
      ).take(3).toList();
      expect(frames, hasLength(3));
    });

    test('a missing sprite is a transcoder failure', () async {
      final overlay = OverlayTimeline(
        sprites: [
          OverlaySprite(
            id: 1,
            path: p.join(dir.path, 'gone.png'),
            width: 8,
            height: 8,
          ),
        ],
        placements: [
          placed(1, {0: const OverlayRect(0, 0, 8, 8)}),
        ],
      );
      await expectLater(
        linuxOverlayFrames(overlay, area, endMs: 1000).toList(),
        throwsA(isA<TranscodeException>()),
      );
    });

    test('a picture is not written over once handed out', () async {
      final kept = <Uint8List>[];
      await for (final frame in linuxOverlayFrames(
        steady(),
        area,
        endMs: 1500,
      )) {
        kept.add(frame as Uint8List);
      }
      expect(kept.first.sublist(0, 4), [255, 0, 0, 255]);
      expect(kept.last.sublist(0, 4), [255, 255, 255, 255]);
    });
  });
}
