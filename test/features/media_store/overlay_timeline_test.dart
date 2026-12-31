import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion_transcoder/submersion_transcoder.dart';

/// The overlay a video export draws over its frames (issue #5143).
void main() {
  group('OverlayPlacement', () {
    final moving = OverlayPlacement(
      spriteId: 1,
      startMs: 0,
      endMs: 1000,
      keys: const [
        OverlayKeyframe(300, OverlayRect(20, 40, 10, 10)),
        OverlayKeyframe(100, OverlayRect(0, 0, 10, 10)),
      ],
    );

    test('holds the first key before it', () {
      expect(moving.rectAt(50), const OverlayRect(0, 0, 10, 10));
    });

    test('interpolates between the keys around a moment', () {
      expect(moving.rectAt(200), const OverlayRect(10, 20, 10, 10));
    });

    test('holds the last key after it', () {
      expect(moving.rectAt(900), const OverlayRect(20, 40, 10, 10));
    });

    test('is active from its start up to, not at, its end', () {
      expect(moving.activeAt(0), isTrue);
      expect(moving.activeAt(999.9), isTrue);
      expect(moving.activeAt(1000), isFalse);
      expect(moving.activeAt(-1), isFalse);
    });

    test('a single key is a fixed rect', () {
      final fixed = OverlayPlacement(
        spriteId: 2,
        startMs: 500,
        endMs: 1500,
        keys: const [OverlayKeyframe(0, OverlayRect(5, 6, 7, 8))],
      );
      expect(fixed.rectAt(1200), const OverlayRect(5, 6, 7, 8));
    });
  });

  test('toChannel carries the sprites and the placements', () {
    final sprite = p.join(Directory.systemTemp.path, 's', '3.png');
    final timeline = OverlayTimeline(
      sprites: [OverlaySprite(id: 3, path: sprite, width: 64, height: 32)],
      placements: [
        OverlayPlacement(
          spriteId: 3,
          startMs: 0,
          endMs: 2000,
          keys: const [
            OverlayKeyframe(0, OverlayRect(1, 2, 64, 32)),
            OverlayKeyframe(2000, OverlayRect(11, 12, 64, 32)),
          ],
        ),
      ],
    );
    expect(timeline.toChannel(), {
      'sprites': [
        {'id': 3, 'path': sprite, 'w': 64, 'h': 32},
      ],
      'placements': [
        {
          's': 3,
          'a': 0,
          'b': 2000,
          'k': [
            [0, 1.0, 2.0, 64.0, 32.0],
            [2000, 11.0, 12.0, 64.0, 32.0],
          ],
        },
      ],
    });
    expect(timeline.isEmpty, isFalse);
    expect(OverlayTimeline(sprites: const [], placements: []).isEmpty, isTrue);
  });

  group('scaledOutputSize', () {
    test('scales a landscape clip to the short side', () {
      expect(scaledOutputSize(width: 3840, height: 2160, shortSide: 1080), (
        width: 1920,
        height: 1080,
      ));
    });

    test('scales a portrait clip to the short side', () {
      expect(scaledOutputSize(width: 1080, height: 1920, shortSide: 720), (
        width: 720,
        height: 1280,
      ));
    });

    test('never upscales', () {
      expect(scaledOutputSize(width: 1280, height: 720, shortSide: 1080), (
        width: 1280,
        height: 720,
      ));
    });

    test('no short side keeps the source size', () {
      expect(scaledOutputSize(width: 1000, height: 563), (
        width: 1000,
        height: 563,
      ));
    });

    test('a scaled size is even on both sides', () {
      final size = scaledOutputSize(width: 1000, height: 563, shortSide: 360);
      expect(size.width.isEven, isTrue);
      expect(size.height.isEven, isTrue);
      expect(size.height, 360);
    });
  });
}
