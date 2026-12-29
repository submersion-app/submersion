import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/core/services/images/profile_photo_codec.dart';

/// A solid-colour JPEG of the given size, for feeding the codec.
Uint8List _jpeg(int width, int height) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(120, 60, 30));
  return Uint8List.fromList(img.encodeJpg(image, quality: 90));
}

img.Image _decode(Uint8List bytes) => img.decodeImage(bytes)!;

void main() {
  test('a transparent PNG encodes onto white, not black', () {
    // Fully transparent pixels carry rgb 0 and JPEG has no alpha channel.
    // package:image's JPEG encoder blends alpha onto white; this pins that,
    // so a transparent dive center logo never lands on a black square.
    final source = img.Image(width: 64, height: 64, numChannels: 4);
    img.fill(source, color: img.ColorRgba8(0, 0, 0, 0));
    final png = Uint8List.fromList(img.encodePng(source));

    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: png,
        spec: ImageEncodeSpec.avatar,
        declaredName: 'logo.png',
      ),
    );

    expect(result.outcome, ImageEncodeOutcome.encoded);
    final centre = _decode(result.bytes!).getPixel(32, 32);
    expect(centre.r, greaterThanOrEqualTo(250));
    expect(centre.g, greaterThanOrEqualTo(250));
    expect(centre.b, greaterThanOrEqualTo(250));
  });

  /// A 64x64 transparent PNG with an opaque [stroke] block in its top half,
  /// standing in for a logo exported on a transparent background.
  Uint8List logoPng(img.Color stroke) {
    final source = img.Image(width: 64, height: 64, numChannels: 4);
    img.fill(source, color: img.ColorRgba8(255, 255, 255, 0));
    img.fillRect(source, x1: 0, y1: 0, x2: 63, y2: 31, color: stroke);
    return Uint8List.fromList(img.encodePng(source));
  }

  test('a white logo on transparency keeps contrast on a dark backing', () {
    // Issue #5153: the JPEG encoder blended transparency onto white, so a
    // white logo was stored white on white.
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: logoPng(img.ColorRgba8(255, 255, 255, 255)),
        spec: ImageEncodeSpec.avatar,
        declaredName: 'logo.png',
      ),
    );

    expect(result.outcome, ImageEncodeOutcome.encoded);
    final out = _decode(result.bytes!);
    expect(out.getPixel(32, 8).r, greaterThanOrEqualTo(240));
    final background = out.getPixel(32, 56);
    expect(background.r, lessThanOrEqualTo(40));
    expect(background.g, lessThanOrEqualTo(40));
    expect(background.b, lessThanOrEqualTo(40));
  });

  test('a grey+alpha PNG logo is flattened onto its backing too', () {
    // Optimisers often store monochrome art as grey+alpha, which decodes to a
    // 2-channel image. The JPEG encoder only blends pixels with more than 3
    // channels, so relying on it left these on their raw grey.
    // Built from raw interleaved grey+alpha bytes: package:image's convert()
    // and setPixelRgba both leave a 2-channel image's alpha at full. White
    // strokes in the top half; white at alpha 0 below, as exporters store it.
    final greyAlpha = Uint8List(64 * 64 * 2);
    for (var i = 0; i < 64 * 64; i++) {
      greyAlpha[i * 2] = 255;
      greyAlpha[i * 2 + 1] = i < 64 * 32 ? 255 : 0;
    }
    final png = Uint8List.fromList(
      img.encodePng(
        img.Image.fromBytes(
          width: 64,
          height: 64,
          bytes: greyAlpha.buffer,
          numChannels: 2,
        ),
      ),
    );
    expect(img.decodePng(png)!.numChannels, 2, reason: 'precondition');

    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: png,
        spec: ImageEncodeSpec.avatar,
        declaredName: 'logo.png',
      ),
    );

    final out = _decode(result.bytes!);
    expect(out.getPixel(32, 8).r, greaterThanOrEqualTo(240));
    final background = out.getPixel(32, 56);
    expect(background.r, lessThanOrEqualTo(40));
    expect(background.g, lessThanOrEqualTo(40));
    expect(background.b, lessThanOrEqualTo(40));
  });

  for (final (format, what) in [
    (img.Format.uint8, 'greyscale'),
    (img.Format.uint1, 'black and white'),
    (img.Format.uint16, '16-bit greyscale'),
  ]) {
    for (final (spec, use) in [
      (ImageEncodeSpec.avatar, 'an avatar'),
      (ImageEncodeSpec.stampSource, 'a stamp photo'),
    ]) {
      test('a $what PNG stays grey as $use', () {
        // One channel per pixel, as a scanner stores it. The JPEG encoder
        // reads the missing green and blue as 0, which turned the paper red.
        final source = img.Image(
          width: 64,
          height: 64,
          numChannels: 1,
          format: format,
        );
        for (final pixel in source) {
          pixel.r = pixel.y < 32 ? 0 : pixel.maxChannelValue;
        }

        final result = runImageEncodeRequest(
          ImageEncodeRequest.fromBytes(
            bytes: Uint8List.fromList(img.encodePng(source)),
            spec: spec,
            declaredName: 'scan.png',
          ),
        );

        final out = _decode(result.bytes!);
        for (final (y, level) in [(8, 0), (56, 255)]) {
          final pixel = out.getPixel(32, y);
          expect(pixel.r, closeTo(level, 6), reason: 'red at y $y');
          expect(pixel.g, closeTo(level, 6), reason: 'green at y $y');
          expect(pixel.b, closeTo(level, 6), reason: 'blue at y $y');
        }
      });
    }
  }

  test('a dark logo on transparency still lands on white', () {
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: logoPng(img.ColorRgba8(12, 40, 90, 255)),
        spec: ImageEncodeSpec.avatar,
        declaredName: 'logo.png',
      ),
    );

    final background = _decode(result.bytes!).getPixel(32, 56);
    expect(background.r, greaterThanOrEqualTo(240));
    expect(background.g, greaterThanOrEqualTo(240));
    expect(background.b, greaterThanOrEqualTo(240));
  });

  test('a white card with small transparent corners keeps white corners', () {
    // Only the corners are transparent, so the backing shows in slivers and
    // must stay the encoder's white rather than turning dark.
    final source = img.Image(width: 64, height: 64, numChannels: 4);
    img.fill(source, color: img.ColorRgba8(255, 255, 255, 255));
    img.fillRect(
      source,
      x1: 0,
      y1: 0,
      x2: 7,
      y2: 7,
      color: img.ColorRgba8(0, 0, 0, 0),
    );
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: Uint8List.fromList(img.encodePng(source)),
        spec: ImageEncodeSpec.avatar,
        declaredName: 'card.png',
      ),
    );

    final corner = _decode(result.bytes!).getPixel(2, 2);
    expect(corner.r, greaterThanOrEqualTo(240));
    expect(corner.g, greaterThanOrEqualTo(240));
    expect(corner.b, greaterThanOrEqualTo(240));
  });

  test('an explicit backing wins over the automatic choice', () {
    // The crop dialog passes the backing it previewed, so what the diver saw
    // is what gets stored.
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: logoPng(img.ColorRgba8(255, 255, 255, 255)),
        spec: ImageEncodeSpec.avatar,
        declaredName: 'logo.png',
        transparentBacking: const Color(0xFF00FF00),
      ),
    );

    final background = _decode(result.bytes!).getPixel(32, 56);
    expect(background.r, lessThanOrEqualTo(40));
    expect(background.g, greaterThanOrEqualTo(220));
    expect(background.b, lessThanOrEqualTo(40));
  });

  group('stampSource', () {
    test('a large photo is scaled to 1600 px and keeps its shape', () {
      final result = runImageEncodeRequest(
        ImageEncodeRequest.fromBytes(
          bytes: _jpeg(2400, 1800),
          spec: ImageEncodeSpec.stampSource,
        ),
      );

      expect(result.outcome, ImageEncodeOutcome.encoded);
      final out = _decode(result.bytes!);
      expect(out.width, 1600);
      expect(out.height, 1200);
    });

    for (final (palette, format, where) in [
      (false, img.Format.uint8, ''),
      (true, img.Format.uint8, ', in a palette image too'),
      (true, img.Format.uint1, ', in a two-colour palette image too'),
      (false, img.Format.uint1, ', in a black and white image too'),
    ]) {
      test('thin strokes are averaged when scaled down$where', () {
        // Black and white columns one pixel wide: picking single pixels
        // gives one or the other, averaging gives the grey between them.
        final source = img.Image(
          width: 3200,
          height: 64,
          format: format,
          numChannels: palette || format == img.Format.uint1 ? 1 : 3,
          withPalette: palette,
        );
        if (palette) {
          source.palette!
            ..setRgb(0, 0, 0, 0)
            ..setRgb(1, 255, 255, 255);
        }
        for (final pixel in source) {
          if (palette) {
            pixel.index = pixel.x.isEven ? 0 : 1;
          } else {
            final level = pixel.x.isEven ? 0 : pixel.maxChannelValue;
            pixel.setRgb(level, level, level);
          }
        }

        final result = runImageEncodeRequest(
          ImageEncodeRequest.fromBytes(
            bytes: Uint8List.fromList(img.encodePng(source)),
            spec: ImageEncodeSpec.stampSource,
          ),
        );

        final out = _decode(result.bytes!);
        expect(out.width, 1600);
        for (var x = 100; x < 1500; x += 97) {
          expect(out.getPixel(x, 16).r, inInclusiveRange(100, 155));
        }
      });
    }

    test('a white stamp on transparency still lands on white paper', () {
      final source = img.Image(width: 64, height: 64, numChannels: 4);
      img.fill(source, color: img.ColorRgba8(0, 0, 0, 0));
      img.fillCircle(
        source,
        x: 32,
        y: 32,
        radius: 20,
        color: img.ColorRgba8(255, 255, 255, 255),
      );

      final result = runImageEncodeRequest(
        ImageEncodeRequest.fromBytes(
          bytes: Uint8List.fromList(img.encodePng(source)),
          spec: ImageEncodeSpec.stampSource,
        ),
      );

      final corner = _decode(result.bytes!).getPixel(0, 0);
      expect(corner.r, greaterThanOrEqualTo(240));
    });
  });

  test('a landscape source becomes a 512x512 square', () {
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: _jpeg(1600, 900),
        spec: ImageEncodeSpec.avatar,
      ),
    );

    expect(result.outcome, ImageEncodeOutcome.encoded);
    final out = _decode(result.bytes!);
    expect(out.width, 512);
    expect(out.height, 512);
  });

  test('a portrait source becomes a 512x512 square', () {
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: _jpeg(900, 1600),
        spec: ImageEncodeSpec.avatar,
      ),
    );

    final out = _decode(result.bytes!);
    expect(out.width, 512);
    expect(out.height, 512);
  });

  test('a source smaller than the ceiling is not upscaled', () {
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: _jpeg(200, 200),
        spec: ImageEncodeSpec.avatar,
      ),
    );

    final out = _decode(result.bytes!);
    expect(out.width, 200);
    expect(out.height, 200);
  });

  test('an explicit crop rect selects that region', () {
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: _jpeg(1000, 1000),
        spec: ImageEncodeSpec.avatar,
        cropRect: const Rect.fromLTWH(100, 100, 400, 400),
      ),
    );

    final out = _decode(result.bytes!);
    expect(out.width, 400, reason: '400px crop is under the 512 ceiling');
    expect(out.height, 400);
  });

  test('the certification spec preserves aspect ratio', () {
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: _jpeg(4000, 2000),
        spec: ImageEncodeSpec.certificationCard,
      ),
    );

    final out = _decode(result.bytes!);
    expect(out.width, 2000);
    expect(out.height, 1000);
  });

  test('undecodable bytes report undecodable, not a throw', () {
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: Uint8List.fromList([0, 1, 2, 3, 4]),
        spec: ImageEncodeSpec.avatar,
        declaredName: 'broken.jpg',
      ),
    );

    expect(result.outcome, ImageEncodeOutcome.undecodable);
    expect(result.bytes, isNull);
  });

  test('short unnamed bytes report undecodable, not a throw', () {
    // With no name, package:image probes every format, and its PSD probe
    // reads past the end of a short buffer with a RangeError, an Error
    // rather than an Exception.
    for (final bytes in [
      [1, 2],
      [4, 5, 6],
    ]) {
      final result = runImageEncodeRequest(
        ImageEncodeRequest.fromBytes(
          bytes: Uint8List.fromList(bytes),
          spec: ImageEncodeSpec.avatar,
        ),
      );

      expect(result.outcome, ImageEncodeOutcome.undecodable, reason: '$bytes');
      expect(result.bytes, isNull);
    }
  });

  test('a source above maxSourcePixels reports tooLarge', () {
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: _jpeg(1000, 1000),
        spec: ImageEncodeSpec.avatar,
        maxSourcePixels: 500 * 500,
      ),
    );

    expect(result.outcome, ImageEncodeOutcome.tooLarge);
    expect(result.bytes, isNull);
  });

  test('the encoded output is a real JPEG under the size budget', () {
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: _jpeg(2000, 2000),
        spec: ImageEncodeSpec.avatar,
      ),
    );

    expect(result.sizeBytes, result.bytes!.length);
    // JPEG SOI marker.
    expect(result.bytes!.sublist(0, 2), [0xFF, 0xD8]);
  });

  test('EXIF orientation 6 is baked before cropping', () {
    // Orientation 6 means "rotate 90 degrees clockwise to display upright".
    // Build a 200x100 image whose LEFT half is red. Displayed upright it is
    // 100x200 with red on TOP, so cropping the top-left 100x100 must come
    // back red. If orientation were baked after the crop, that same rect
    // would select from the unrotated buffer and the result would differ.
    final source = img.Image(width: 200, height: 100);
    img.fill(source, color: img.ColorRgb8(0, 0, 255));
    img.fillRect(
      source,
      x1: 0,
      y1: 0,
      x2: 99,
      y2: 99,
      color: img.ColorRgb8(255, 0, 0),
    );
    source.exif.imageIfd.orientation = 6;
    final bytes = Uint8List.fromList(img.encodeJpg(source, quality: 95));

    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: bytes,
        spec: ImageEncodeSpec.avatar,
        declaredName: 'rotated.jpg',
        cropRect: const Rect.fromLTWH(0, 0, 100, 100),
      ),
    );

    expect(result.outcome, ImageEncodeOutcome.encoded);
    final out = _decode(result.bytes!);
    final pixel = out.getPixel(50, 50);
    expect(
      pixel.r,
      greaterThan(pixel.b),
      reason:
          'orientation must be baked before the crop is applied, or the '
          'crop selects the wrong region',
    );
  });

  test('PNG bytes decode when no name is declared', () {
    // Contact photos arrive with no filename and are not guaranteed to be
    // JPEG, so they are encoded with declaredName null and the format probed.
    final image = img.Image(width: 300, height: 200);
    img.fill(image, color: img.ColorRgb8(20, 90, 160));
    final png = Uint8List.fromList(img.encodePng(image));

    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(bytes: png, spec: ImageEncodeSpec.avatar),
    );

    expect(result.outcome, ImageEncodeOutcome.encoded);
    final out = _decode(result.bytes!);
    expect(out.width, out.height, reason: 'avatars are square');
  });

  test('a file whose extension does not match its bytes is read by its '
      'signature', () {
    // decodeNamedImage picks the decoder by extension alone, so PNG bytes
    // called '.jpg' (common in Downloads) once failed in the JPEG decoder.
    final image = img.Image(width: 120, height: 120);
    img.fill(image, color: img.ColorRgb8(20, 90, 160));
    final png = Uint8List.fromList(img.encodePng(image));

    final mislabelled = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: png,
        spec: ImageEncodeSpec.avatar,
        declaredName: 'contact.jpg',
      ),
    );

    expect(mislabelled.outcome, ImageEncodeOutcome.encoded);
    final out = _decode(mislabelled.bytes!);
    expect(out.width, 120);
    final centre = out.getPixel(60, 60);
    expect(centre.b, greaterThan(centre.r));
  });

  test('the signature fallback trusts no permissive format', () {
    // TGA has no magic number and its probe accepts loose bytes, so the
    // generic probe reads a TGA that the fallback must not: arbitrary bytes
    // named .jpg would otherwise be stored as a garbage picture.
    final image = img.Image(width: 8, height: 8);
    img.fill(image, color: img.ColorRgb8(200, 40, 40));
    final tga = Uint8List.fromList(img.encodeTga(image));
    expect(
      img.decodeImage(tga),
      isNotNull,
      reason:
          'the generic probe reads it, so only the fallback list can '
          'refuse it',
    );

    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: tga,
        spec: ImageEncodeSpec.avatar,
        declaredName: 'card.jpg',
      ),
    );

    expect(result.outcome, ImageEncodeOutcome.undecodable);
  });

  test('an unknown extension is read by signature alone, never by a '
      'permissive format', () {
    final image = img.Image(width: 8, height: 8);
    img.fill(image, color: img.ColorRgb8(200, 40, 40));
    final tga = Uint8List.fromList(img.encodeTga(image));
    final jpeg = Uint8List.fromList(img.encodeJpg(image));

    ImageEncodeOutcome outcome(Uint8List bytes, String name) =>
        runImageEncodeRequest(
          ImageEncodeRequest.fromBytes(
            bytes: bytes,
            spec: ImageEncodeSpec.avatar,
            declaredName: name,
          ),
        ).outcome;

    // A browser download can end in .jpeg_large or similar.
    expect(outcome(jpeg, 'card.jpeg_large'), ImageEncodeOutcome.encoded);
    expect(outcome(tga, 'card.jpeg_large'), ImageEncodeOutcome.undecodable);
  });

  test('the fallback skips the format the name already tried', () {
    // A corrupt card.jpg fails in the JPEG decoder; the fallback must not
    // decode it as JPEG a second time, but still tries every other format.
    final image = img.Image(width: 16, height: 16);
    img.fill(image, color: img.ColorRgb8(10, 120, 200));
    final jpeg = Uint8List.fromList(img.encodeJpg(image));
    final png = Uint8List.fromList(img.encodePng(image));

    expect(decodeImageBySignature(jpeg), isNotNull);
    expect(decodeImageBySignature(jpeg, skip: img.ImageFormat.jpg), isNull);
    expect(decodeImageBySignature(png, skip: img.ImageFormat.jpg), isNotNull);
  });
}
