import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_crop_geometry.dart';

void main() {
  test('identity transform over a square child selects the whole source', () {
    final rect = cropRectInSourcePixels(
      transform: Matrix4.identity(),
      viewport: const Size(300, 300),
      childSize: const Size(300, 300),
      sourceSize: const Size(1200, 1200),
    );

    expect(rect.left, closeTo(0, 0.01));
    expect(rect.top, closeTo(0, 0.01));
    expect(rect.width, closeTo(1200, 0.01));
    expect(rect.height, closeTo(1200, 0.01));
  });

  test('a 2x zoom selects half the source in each axis', () {
    // InteractiveViewer's controller holds the scene-to-viewport transform,
    // so a 2x zoom means the viewport shows half as much of the child.
    final transform = Matrix4.identity()..scaleByDouble(2.0, 2.0, 1.0, 1.0);

    final rect = cropRectInSourcePixels(
      transform: transform,
      viewport: const Size(300, 300),
      childSize: const Size(300, 300),
      sourceSize: const Size(1200, 1200),
    );

    expect(rect.width, closeTo(600, 0.01));
    expect(rect.height, closeTo(600, 0.01));
  });

  test('the result is independent of device pixel ratio', () {
    // The same gesture expressed at two viewport sizes must select the same
    // region of the SOURCE, which is what makes the stored image identical
    // on a 1x and a 3x screen.
    final small = cropRectInSourcePixels(
      transform: Matrix4.identity(),
      viewport: const Size(200, 200),
      childSize: const Size(200, 200),
      sourceSize: const Size(1000, 1000),
    );
    final large = cropRectInSourcePixels(
      transform: Matrix4.identity(),
      viewport: const Size(600, 600),
      childSize: const Size(600, 600),
      sourceSize: const Size(1000, 1000),
    );

    expect(small.width, closeTo(large.width, 0.01));
    expect(small.height, closeTo(large.height, 0.01));
    expect(small.left, closeTo(large.left, 0.01));
  });

  test('a pan beyond the image is clamped into bounds', () {
    final transform = Matrix4.identity()
      ..translateByDouble(500.0, 500.0, 0.0, 1.0);

    final rect = cropRectInSourcePixels(
      transform: transform,
      viewport: const Size(300, 300),
      childSize: const Size(300, 300),
      sourceSize: const Size(1200, 1200),
    );

    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(1200));
    expect(rect.bottom, lessThanOrEqualTo(1200));
    expect(rect.width, greaterThan(0));
    expect(rect.height, greaterThan(0));
  });

  test('a non-square child scales each axis independently', () {
    // A landscape source laid out at cover scale inside a square viewport.
    final rect = cropRectInSourcePixels(
      transform: Matrix4.identity(),
      viewport: const Size(300, 300),
      childSize: const Size(600, 300),
      sourceSize: const Size(1200, 600),
    );

    // The viewport covers the left half of the child, so the left half of
    // the source.
    expect(rect.width, closeTo(600, 0.01));
    expect(rect.height, closeTo(600, 0.01));
  });

  test('a degenerate transform never yields an empty rect', () {
    // Panning far past the bottom-right corner must still leave the codec a
    // croppable region rather than a zero-area rectangle.
    final transform = Matrix4.identity()
      ..translateByDouble(-5000.0, -5000.0, 0.0, 1.0);

    final rect = cropRectInSourcePixels(
      transform: transform,
      viewport: const Size(300, 300),
      childSize: const Size(300, 300),
      sourceSize: const Size(1200, 1200),
    );

    expect(rect.width, greaterThan(0));
    expect(rect.height, greaterThan(0));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.top, greaterThanOrEqualTo(0));
  });

  group('initialCropTransform', () {
    /// What would be saved if the diver changed nothing: the starting view
    /// of a [source] photo mapped back to its pixels.
    Rect untouched(Size source, Rect? startFrame) {
      const viewport = Size(300, 300);
      final cover = viewport.width / source.shortestSide;
      final child = source * cover;
      return cropRectInSourcePixels(
        transform: initialCropTransform(
          viewport: viewport,
          childSize: child,
          startFrame: startFrame,
        ),
        viewport: viewport,
        childSize: child,
        sourceSize: source,
      );
    }

    void expectRect(Rect actual, Rect expected) {
      expect(actual.left, closeTo(expected.left, 0.01));
      expect(actual.top, closeTo(expected.top, 0.01));
      expect(actual.width, closeTo(expected.width, 0.01));
      expect(actual.height, closeTo(expected.height, 0.01));
    }

    const landscape = Size(4000, 3000);
    const portrait = Size(3000, 4000);

    test('no frame shows the centred square', () {
      expectRect(
        untouched(landscape, null),
        const Rect.fromLTWH(500, 0, 3000, 3000),
      );
    });

    test('a frame is centred with a quarter more room than it needs', () {
      // 400 x 600 px, so 600 * 1.25 across.
      expectRect(
        untouched(landscape, const Rect.fromLTWH(0.4, 0.4, 0.1, 0.2)),
        Rect.fromCenter(
          center: const Offset(1800, 1500),
          width: 750,
          height: 750,
        ),
      );
    });

    test('a frame on a portrait photo is centred too', () {
      expectRect(
        untouched(portrait, const Rect.fromLTWH(0.4, 0.1, 0.2, 0.15)),
        Rect.fromCenter(
          center: const Offset(1500, 700),
          width: 750,
          height: 750,
        ),
      );
    });

    test('a frame in the corner stays inside the photo', () {
      final rect = untouched(
        landscape,
        const Rect.fromLTWH(0.95, 0.9, 0.05, 0.1),
      );
      expect(rect.right, closeTo(4000, 0.01));
      expect(rect.bottom, closeTo(3000, 0.01));
    });

    test('a tiny frame stops at the zoom limit', () {
      expectRect(
        untouched(landscape, const Rect.fromLTWH(0.5, 0.5, 0.02, 0.02)),
        Rect.fromCenter(
          center: const Offset(2040, 1530),
          width: 600,
          height: 600,
        ),
      );
    });

    test('a frame as tall as the photo still fills the square', () {
      expectRect(
        untouched(landscape, const Rect.fromLTWH(0.6, 0, 0.3, 1)),
        const Rect.fromLTWH(1000, 0, 3000, 3000),
      );
    });
  });
}
