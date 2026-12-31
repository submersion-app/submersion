import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/core/services/images/profile_photo_codec.dart';
import 'package:submersion/core/services/images/transparent_backing.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_crop_dialog.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_crop_mask.dart';

import '../../../helpers/test_app.dart';

Uint8List _jpeg(int width, int height) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(120, 60, 30));
  return Uint8List.fromList(img.encodeJpg(image, quality: 90));
}

/// Alternates real async progress with frame pumps.
///
/// The dialog does two things fakeAsync cannot drive: `instantiateImageCodec`
/// decodes on the engine, and `encodeStoredImage` spawns a real isolate
/// through `compute`. Both need `runAsync` to make progress. Pumping is still
/// manual rather than `pumpAndSettle`, because the dialog shows a
/// CircularProgressIndicator during each of those phases and an animating
/// spinner never settles.
Future<void> _settle(WidgetTester tester, {int rounds = 15}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

void main() {
  group('profilePhotoThumbnailSize', () {
    test('bounds a tall, narrow source on both axes', () {
      // Bounding only the width would scale 100 x 100,000 UP to about
      // 128 x 128,000 before the backing analysis reads it back.
      expect(profilePhotoThumbnailSize(100, 100000), (width: 1, height: 128));
      expect(profilePhotoThumbnailSize(4000, 3000), (width: 128, height: 96));
    });

    test('never upscales a small source', () {
      expect(profilePhotoThumbnailSize(50, 40), (width: 50, height: 40));
    });
  });

  testWidgets('cancel returns null', (tester) async {
    Uint8List? result;
    var completed = false;

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showProfilePhotoCropDialog(
                context: context,
                sourceBytes: _jpeg(800, 600),
                declaredName: 'pick.jpg',
              );
              completed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await _settle(tester);

    expect(find.text('Adjust Photo'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await _settle(tester);

    expect(completed, isTrue);
    expect(result, isNull);
  });

  testWidgets('save returns encoded square bytes', (tester) async {
    Uint8List? result;

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showProfilePhotoCropDialog(
                context: context,
                sourceBytes: _jpeg(800, 600),
                declaredName: 'pick.jpg',
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await _settle(tester);

    await tester.tap(find.text('Save'));
    await _settle(tester, rounds: 30);

    expect(result, isNotNull);
    final out = img.decodeImage(result!)!;
    expect(out.width, out.height, reason: 'the stored photo must be square');
    expect(out.width, lessThanOrEqualTo(512));
  });

  // Tropical light fills its app bar with primary, the colour a stock
  // TextButton paints in, so Cancel (the only way out) vanished.
  testWidgets('Cancel takes the app bar foreground on a primary fill', (
    tester,
  ) async {
    const primary = Color(0xFF007D6F);
    const foreground = Color(0xFFFFFFFF);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Theme(
          data: ThemeData(
            colorScheme: const ColorScheme.light(primary: primary),
            appBarTheme: const AppBarTheme(
              backgroundColor: primary,
              foregroundColor: foreground,
            ),
          ),
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showProfilePhotoCropDialog(
                context: context,
                sourceBytes: _jpeg(400, 400),
                declaredName: 'pick.jpg',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await _settle(tester);

    final cancel = tester.renderObject<RenderParagraph>(find.text('Cancel'));
    expect(cancel.text.style?.color, foreground);
  });

  testWidgets('the dialog shows the repositioning hint', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showProfilePhotoCropDialog(
              context: context,
              sourceBytes: _jpeg(400, 400),
              declaredName: 'pick.jpg',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await _settle(tester);

    expect(find.text('Drag to reposition, pinch to zoom'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  testWidgets('the default crop is the centre of a landscape photo', (
    tester,
  ) async {
    // Left third red, middle third green, right third blue. With
    // `constrained: false` an uninitialised transform anchors the child at the
    // origin, so the default crop would take the RED left edge. Centring the
    // initial view makes it GREEN, which also matches what the codec does when
    // no crop rect is supplied.
    final source = img.Image(width: 900, height: 300);
    img.fillRect(
      source,
      x1: 0,
      y1: 0,
      x2: 299,
      y2: 299,
      color: img.ColorRgb8(255, 0, 0),
    );
    img.fillRect(
      source,
      x1: 300,
      y1: 0,
      x2: 599,
      y2: 299,
      color: img.ColorRgb8(0, 255, 0),
    );
    img.fillRect(
      source,
      x1: 600,
      y1: 0,
      x2: 899,
      y2: 299,
      color: img.ColorRgb8(0, 0, 255),
    );
    final bytes = Uint8List.fromList(img.encodeJpg(source, quality: 95));

    Uint8List? result;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showProfilePhotoCropDialog(
                context: context,
                sourceBytes: bytes,
                declaredName: 'wide.jpg',
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await _settle(tester);
    await tester.tap(find.text('Save'));
    await _settle(tester, rounds: 30);

    expect(result, isNotNull);
    final out = img.decodeImage(result!)!;
    final centre = out.getPixel(out.width ~/ 2, out.height ~/ 2);
    expect(
      centre.g,
      greaterThan(centre.r),
      reason: 'the default crop must centre on the photo, not its left edge',
    );
    expect(centre.g, greaterThan(centre.b));
  });

  /// Opens the dialog on [bytes] and returns a getter for its result.
  Future<Uint8List? Function()> openDialog(
    WidgetTester tester,
    Uint8List bytes,
    String name, {
    ProfilePhotoCropMask mask = ProfilePhotoCropMask.circle,
  }) async {
    Uint8List? result;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showProfilePhotoCropDialog(
                context: context,
                sourceBytes: bytes,
                declaredName: name,
                mask: mask,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
    return () => result;
  }

  testWidgets('a white transparent logo previews and saves on the dark '
      'backing (#5153)', (tester) async {
    // White strokes in the top half, transparent below: a club logo exported
    // for dark backgrounds. The encoder used to put it on white, white on
    // white, while the preview drew it over the dark dialog.
    final source = img.Image(width: 400, height: 400, numChannels: 4);
    img.fill(source, color: img.ColorRgba8(255, 255, 255, 0));
    img.fillRect(
      source,
      x1: 0,
      y1: 0,
      x2: 399,
      y2: 199,
      color: img.ColorRgba8(255, 255, 255, 255),
    );
    final result = await openDialog(
      tester,
      Uint8List.fromList(img.encodePng(source)),
      'logo.png',
    );

    final backing = tester.widget<ColoredBox>(
      find.byKey(profilePhotoCropBackingKey),
    );
    expect(backing.color, darkAvatarBacking);

    await tester.tap(find.text('Save'));
    await _settle(tester, rounds: 30);

    final out = img.decodeImage(result()!)!;
    final bottom = out.getPixel(out.width ~/ 2, out.height - 8);
    expect(bottom.r, lessThanOrEqualTo(40));
    expect(bottom.g, lessThanOrEqualTo(40));
    expect(bottom.b, lessThanOrEqualTo(40));
  });

  testWidgets('a grey+alpha logo saves on the backing it previewed', (
    tester,
  ) async {
    // Raw interleaved grey+alpha bytes: white strokes on the top half, white
    // at alpha 0 below. The JPEG encoder ignores a 2-channel image's alpha,
    // so this stored solid white until the codec flattened it by hand.
    final greyAlpha = Uint8List(400 * 400 * 2);
    for (var i = 0; i < 400 * 400; i++) {
      greyAlpha[i * 2] = 255;
      greyAlpha[i * 2 + 1] = i < 400 * 200 ? 255 : 0;
    }
    final result = await openDialog(
      tester,
      Uint8List.fromList(
        img.encodePng(
          img.Image.fromBytes(
            width: 400,
            height: 400,
            bytes: greyAlpha.buffer,
            numChannels: 2,
          ),
        ),
      ),
      'logo.png',
    );

    final backing = tester.widget<ColoredBox>(
      find.byKey(profilePhotoCropBackingKey),
    );
    expect(backing.color, darkAvatarBacking);

    await tester.tap(find.text('Save'));
    await _settle(tester, rounds: 30);

    final out = img.decodeImage(result()!)!;
    final bottom = out.getPixel(out.width ~/ 2, out.height - 8);
    expect(bottom.r, lessThanOrEqualTo(40));
    expect(bottom.g, lessThanOrEqualTo(40));
    expect(bottom.b, lessThanOrEqualTo(40));
  });

  testWidgets('a dark transparent logo previews and saves on white', (
    tester,
  ) async {
    final source = img.Image(width: 400, height: 400, numChannels: 4);
    img.fill(source, color: img.ColorRgba8(0, 0, 0, 0));
    img.fillRect(
      source,
      x1: 0,
      y1: 0,
      x2: 399,
      y2: 199,
      color: img.ColorRgba8(12, 40, 90, 255),
    );
    final result = await openDialog(
      tester,
      Uint8List.fromList(img.encodePng(source)),
      'logo.png',
    );

    final backing = tester.widget<ColoredBox>(
      find.byKey(profilePhotoCropBackingKey),
    );
    expect(backing.color, lightAvatarBacking);

    await tester.tap(find.text('Save'));
    await _settle(tester, rounds: 30);

    final out = img.decodeImage(result()!)!;
    final bottom = out.getPixel(out.width ~/ 2, out.height - 8);
    expect(bottom.r, greaterThanOrEqualTo(240));
    expect(bottom.g, greaterThanOrEqualTo(240));
    expect(bottom.b, greaterThanOrEqualTo(240));
  });

  testWidgets('an opaque photo previews with no backing', (tester) async {
    await openDialog(tester, _jpeg(800, 600), 'pick.jpg');

    expect(find.text('Save'), findsOneWidget);
    expect(find.byKey(profilePhotoCropBackingKey), findsNothing);
  });

  group('zooming out', () {
    /// Opens the dialog on a 1200x400 photo, pinches it as small as it goes
    /// and returns what Save stores.
    Future<img.Image> pinchAndSave(
      WidgetTester tester,
      ImageEncodeSpec spec,
    ) async {
      Uint8List? result;
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showProfilePhotoCropDialog(
                  context: context,
                  sourceBytes: _jpeg(1200, 400),
                  declaredName: 'wide.jpg',
                  spec: spec,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);

      final centre = tester.getCenter(find.byKey(profilePhotoCropMaskKey));
      final left = await tester.startGesture(centre - const Offset(150, 0));
      final right = await tester.startGesture(centre + const Offset(150, 0));
      for (var i = 0; i < 14; i++) {
        await left.moveBy(const Offset(10, 0));
        await right.moveBy(const Offset(-10, 0));
        await tester.pump();
      }
      await left.up();
      await right.up();
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.text('Save'));
      await _settle(tester, rounds: 30);
      return img.decodeImage(result!)!;
    }

    testWidgets('a photo not stored square can be kept whole', (tester) async {
      final out = await pinchAndSave(tester, ImageEncodeSpec.stampSource);

      expect(out.width, 1200);
      expect(out.height, 400);
    });

    testWidgets('an avatar still fills its square', (tester) async {
      final out = await pinchAndSave(tester, ImageEncodeSpec.avatar);

      expect(out.width, 400);
      expect(out.height, 400);
    });
  });

  testWidgets('undecodable bytes report the reason instead of hanging', (
    tester,
  ) async {
    // instantiateImageCodec throws on bytes it cannot read. Unhandled, the
    // exception escapes into the zone and the dialog sits on its spinner with
    // no explanation. A picked file is not guaranteed to be a valid image: it
    // may be corrupt, or a contact photo in a format the engine cannot decode.
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showProfilePhotoCropDialog(
              context: context,
              sourceBytes: Uint8List.fromList([0, 1, 2, 3, 4, 5]),
              declaredName: 'broken.jpg',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await _settle(tester);

    expect(
      find.text('That file could not be read as an image.'),
      findsOneWidget,
    );
    expect(
      find.byType(CircularProgressIndicator),
      findsNothing,
      reason: 'the dialog must not sit on a spinner forever',
    );
    // Cancel remains the way out.
    expect(find.text('Cancel'), findsOneWidget);
  });

  group('the crop mask (#5813)', () {
    Finder viewport() => find.byKey(profilePhotoCropMaskKey);

    /// The outline the viewport is clipped to, at the size it is drawn.
    Path maskPath(WidgetTester tester) {
      final clip = tester.widget<ClipPath>(viewport());
      return clip.clipper!.getClip(tester.getSize(viewport()));
    }

    testWidgets('a circle hides the corners of the square', (tester) async {
      await openDialog(tester, _jpeg(800, 600), 'pick.jpg');

      final side = tester.getSize(viewport()).width;
      final path = maskPath(tester);
      expect(path.contains(Offset(side / 2, side / 2)), isTrue);
      expect(path.contains(Offset(side * 0.1, side * 0.1)), isFalse);
    });

    testWidgets('a rounded square shows what a rounded logo will show', (
      tester,
    ) async {
      await openDialog(
        tester,
        _jpeg(800, 600),
        'pick.jpg',
        mask: const ProfilePhotoCropMask.roundedSquare(cornerFraction: 0.16),
      );

      final side = tester.getSize(viewport()).width;
      final path = maskPath(tester);
      // A tenth of the way in from each corner: hidden by a circle, but
      // inside a square whose corners round over 16% of its side, as the
      // logo field draws a dive centre logo.
      expect(path.contains(Offset(side * 0.1, side * 0.1)), isTrue);
      expect(path.contains(Offset(side * 0.9, side * 0.9)), isTrue);
      // The very corner stays rounded off.
      expect(path.contains(const Offset(1, 1)), isFalse);
    });

    testWidgets('the viewport stays square on a short, wide window', (
      tester,
    ) async {
      // Sized from the whole body, the square took the body's height and the
      // hint and Save button below it then squeezed it into a landscape
      // rectangle: an oval rather than a circle, and a bottom strip that was
      // saved without ever being shown.
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await openDialog(tester, _jpeg(800, 600), 'pick.jpg');

      final size = tester.getSize(viewport());
      expect(size.width, size.height);
      final hint = tester.getTopLeft(
        find.text('Drag to reposition, pinch to zoom'),
      );
      expect(tester.getBottomLeft(viewport()).dy, lessThanOrEqualTo(hint.dy));
    });
  });

  group('the crop square follows the window', () {
    Finder viewport() => find.byKey(profilePhotoCropMaskKey);

    double panX(WidgetTester tester) => tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!
        .value
        .getTranslation()
        .x;

    testWidgets('a window too short for a square draws none and saves '
        'nothing', (tester) async {
      tester.view.physicalSize = const Size(800, 150);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final result = await openDialog(tester, _jpeg(800, 600), 'pick.jpg');

      expect(viewport(), findsNothing);
      await tester.tap(find.text('Save'), warnIfMissed: false);
      await _settle(tester);
      // No crop is computed from a zero-sized square, so the dialog stays.
      expect(result(), isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a portrait photo covers the square and opens centred', (
      tester,
    ) async {
      // A 1:3 photo is laid out one side wide and three tall, so it covers
      // the square across and opens panned up by one side: the middle third.
      final tall = img.Image(width: 300, height: 900);
      img.fill(tall, color: img.ColorRgb8(30, 140, 90));
      await openDialog(
        tester,
        Uint8List.fromList(img.encodeJpg(tall, quality: 90)),
        'tall.jpg',
      );
      final side = tester.getSize(viewport()).width;
      expect(tester.getSize(find.byType(RawImage)), Size(side, side * 3));
      final pan = tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!
          .value
          .getTranslation();
      expect(pan.x, closeTo(0, 0.01));
      expect(pan.y, closeTo(-side, 0.01));
    });

    testWidgets('resizing keeps the framed part of the photo', (tester) async {
      // A 3:1 photo opens centred: the child is three sides wide and the
      // view is panned left by one side.
      final wide = img.Image(width: 900, height: 300);
      img.fill(wide, color: img.ColorRgb8(30, 140, 90));
      await openDialog(
        tester,
        Uint8List.fromList(img.encodeJpg(wide, quality: 90)),
        'wide.jpg',
      );
      final before = tester.getSize(viewport()).width;
      expect(panX(tester), closeTo(-before, 0.01));

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pump();
      await tester.pump();

      final after = tester.getSize(viewport()).width;
      expect(after, isNot(closeTo(before, 1)));
      // Still one side in, at the new side: the same middle third.
      expect(panX(tester), closeTo(-after, 0.01));
    });
  });

  group('startFrame', () {
    /// A blue photo with a red block over [block], normalised against the
    /// photo as it is seen. Stored sideways, with the orientation tag that
    /// turns it upright, when [sideways].
    Uint8List blockPhoto(Rect block, {bool sideways = false}) {
      const width = 800;
      const height = 600;
      final upright = img.Image(width: width, height: height);
      img.fill(upright, color: img.ColorRgb8(0, 0, 255));
      img.fillRect(
        upright,
        x1: (block.left * width).round(),
        y1: (block.top * height).round(),
        x2: (block.right * width).round(),
        y2: (block.bottom * height).round(),
        color: img.ColorRgb8(255, 0, 0),
      );
      if (!sideways) {
        return Uint8List.fromList(img.encodeJpg(upright, quality: 95));
      }
      // Orientation 6 is shown turned a quarter clockwise.
      final stored = img.copyRotate(upright, angle: -90);
      stored.exif.imageIfd.orientation = 6;
      return Uint8List.fromList(img.encodeJpg(stored, quality: 95));
    }

    /// The colour in the middle of what Save stores when nothing is moved.
    Future<img.Pixel> savedCentre(
      WidgetTester tester,
      Uint8List bytes,
      Rect? startFrame,
    ) async {
      Uint8List? result;
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showProfilePhotoCropDialog(
                  context: context,
                  sourceBytes: bytes,
                  startFrame: startFrame,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      await tester.tap(find.text('Save'));
      await _settle(tester, rounds: 30);
      final out = img.decodeImage(result!)!;
      return out.getPixel(out.width ~/ 2, out.height ~/ 2);
    }

    const block = Rect.fromLTWH(0.75, 0.1, 0.15, 0.2);

    testWidgets('without one the middle of the photo is saved', (tester) async {
      final pixel = await savedCentre(tester, blockPhoto(block), null);
      expect(pixel.b, greaterThan(200));
      expect(pixel.r, lessThan(60));
    });

    testWidgets('the framed part is saved', (tester) async {
      final pixel = await savedCentre(tester, blockPhoto(block), block);
      expect(pixel.r, greaterThan(200));
      expect(pixel.b, lessThan(60));
    });

    testWidgets('it is placed on the photo as seen, not as stored', (
      tester,
    ) async {
      final pixel = await savedCentre(
        tester,
        blockPhoto(block, sideways: true),
        block,
      );
      expect(pixel.r, greaterThan(200));
      expect(pixel.b, lessThan(60));
    });
  });
}
