import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/core/services/images/platform_image_decoder.dart';
import 'package:submersion/core/services/images/profile_photo_codec.dart';

/// The head of an ISO media image (HEIC): a size, then the `ftyp` box with
/// the `heic` brand. package:image owns no decoder for it.
Uint8List _heicHead() => Uint8List.fromList([
  0, 0, 0, 0x18, //
  ...'ftypheic'.codeUnits,
  0, 0, 0, 0,
  ...'mif1heic'.codeUnits,
]);

/// Opaque straight RGBA pixels, as the platform codec hands them back.
DecodedPixels _pixels(int width, int height) {
  final rgba = Uint8List(width * height * 4);
  for (var i = 0; i < rgba.length; i += 4) {
    rgba[i] = 30;
    rgba[i + 1] = 90;
    rgba[i + 2] = 150;
    rgba[i + 3] = 255;
  }
  return (rgba: rgba, width: width, height: height);
}

Uint8List _jpeg(int width, int height) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(120, 60, 30));
  return Uint8List.fromList(img.encodeJpg(image, quality: 90));
}

/// [_pixels], red on the left half and blue on the right, to tell which
/// region a crop kept.
DecodedPixels _halves(int width, int height) {
  final rgba = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      final right = x >= width ~/ 2;
      rgba[i] = right ? 0 : 255;
      rgba[i + 2] = right ? 255 : 0;
      rgba[i + 3] = 255;
    }
  }
  return (rgba: rgba, width: width, height: height);
}

Uint8List _png(int width, int height) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(10, 200, 40));
  return Uint8List.fromList(img.encodePng(image));
}

/// A HEIC card photo is read by the platform's own codec, which package:image
/// lacks, then sized and stored as any other photo is (issue #5790).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an ISO media image is decoded by the platform codec and stored at '
      'the spec ceiling', () async {
    final seen = <Uint8List>[];
    final caps = <int>[];
    final fits = <DecodeFit?>[];
    final result = await encodeStoredImage(
      ImageEncodeRequest.fromBytes(
        bytes: _heicHead(),
        spec: ImageEncodeSpec.certificationCard,
        declaredName: 'card.heic',
        maxSourcePixels: 50 * 1000 * 1000,
      ),
      platformDecode: (bytes, maxSourcePixels, {fit}) async {
        seen.add(bytes);
        caps.add(maxSourcePixels);
        fits.add(fit);
        return _pixels(3000, 1500);
      },
    );

    expect(seen, hasLength(1));
    // The request's own cap, not the default, bounds the source.
    expect(caps, [50 * 1000 * 1000]);
    // Uncropped, the card never needs more than its stored ceiling, so the
    // codec decodes no more: a 48 MP HEIC is not held at full size.
    expect(fits, [(edge: 2000, shortest: false, crop: null)]);
    expect(result.outcome, ImageEncodeOutcome.encoded);
    final stored = img.decodeJpg(result.bytes!)!;
    expect(stored.width, 2000);
    expect(stored.height, 1000);
    final centre = stored.getPixel(1000, 500);
    expect(centre.b, greaterThan(centre.r));
  });

  test('an uncropped square spec bounds the shortest edge, the side its '
      'centred square keeps', () async {
    final fits = <DecodeFit?>[];
    await encodeStoredImage(
      ImageEncodeRequest.fromBytes(
        bytes: _heicHead(),
        spec: ImageEncodeSpec.avatar,
      ),
      platformDecode: (bytes, maxSourcePixels, {fit}) async {
        fits.add(fit);
        return _pixels(683, 512);
      },
    );

    expect(fits, [(edge: 512, shortest: true, crop: null)]);
  });

  test('a crop already within the spec is decoded at full size, so its '
      'source pixels line up', () async {
    final fits = <DecodeFit?>[];
    final result = await encodeStoredImage(
      ImageEncodeRequest.fromBytes(
        bytes: _heicHead(),
        spec: ImageEncodeSpec.avatar,
        cropRect: const Rect.fromLTWH(100, 50, 200, 200),
      ),
      platformDecode: (bytes, maxSourcePixels, {fit}) async {
        fits.add(fit);
        return _pixels(800, 600);
      },
    );

    expect(fits, [(edge: 512, shortest: true, crop: 200.0)]);
    expect(result.outcome, ImageEncodeOutcome.encoded);
    final stored = img.decodeJpg(result.bytes!)!;
    expect(stored.width, 200);
    expect(stored.height, 200);
  });

  test('a crop larger than the spec shrinks the decode, and the crop with '
      'it, so a big HEIC is never held at full size', () async {
    final fits = <DecodeFit?>[];
    final result = await encodeStoredImage(
      ImageEncodeRequest.fromBytes(
        bytes: _heicHead(),
        spec: ImageEncodeSpec.avatar,
        // The right half of a 4000 x 3000 source, which is all blue.
        cropRect: const Rect.fromLTWH(2000, 1000, 2000, 2000),
      ),
      platformDecode: (bytes, maxSourcePixels, {fit}) async {
        fits.add(fit);
        // As the engine does: the source shrunk by the factor the fit asks.
        final scale = decodeFitScale(fit!.edge, fit.crop!);
        return _halves((4000 * scale).round(), (3000 * scale).round());
      },
    );

    expect(fits, [(edge: 512, shortest: true, crop: 2000.0)]);
    expect(result.outcome, ImageEncodeOutcome.encoded);
    final stored = img.decodeJpg(result.bytes!)!;
    expect(stored.width, 512);
    expect(stored.height, 512);
    // Every edge of the stored square is from the blue half: the crop was
    // scaled with the decode rather than applied in full-size pixels.
    for (final (x, y) in [(2, 256), (509, 256), (256, 2), (256, 509)]) {
      final pixel = stored.getPixel(x, y);
      expect(pixel.b, greaterThan(200), reason: 'blue at ($x, $y)');
      expect(pixel.r, lessThan(60), reason: 'not red at ($x, $y)');
    }
  });

  test('decoded pixels take a crop scaled to the decode', () {
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: _heicHead(),
        spec: ImageEncodeSpec.avatar,
        cropRect: const Rect.fromLTWH(200, 0, 400, 400),
      ).withDecodedPixels(_halves(400, 200), cropScale: 0.5),
    );

    expect(result.outcome, ImageEncodeOutcome.encoded);
    final stored = img.decodeJpg(result.bytes!)!;
    // The full-size crop from x 200 is x 100 to 300 of the half-size
    // decode, across its middle: red on the left, blue on the right.
    // Applied unscaled it would start at the middle and be all blue.
    expect(stored.width, 200);
    expect(stored.getPixel(10, 100).r, greaterThan(200));
    expect(stored.getPixel(190, 100).b, greaterThan(200));
  });

  test('a platform codec that cannot read the image reports it '
      'undecodable', () async {
    final result = await encodeStoredImage(
      ImageEncodeRequest.fromBytes(
        bytes: _heicHead(),
        spec: ImageEncodeSpec.certificationCard,
        declaredName: 'card.heic',
      ),
      platformDecode: (bytes, maxSourcePixels, {fit}) async =>
          throw Exception('no HEIF decoder on this platform'),
    );

    expect(result.outcome, ImageEncodeOutcome.undecodable);
    expect(result.error, contains('no HEIF decoder'));
  });

  test('a source over the pixel cap is refused as too large', () async {
    final result = await encodeStoredImage(
      ImageEncodeRequest.fromBytes(
        bytes: _heicHead(),
        spec: ImageEncodeSpec.certificationCard,
        declaredName: 'card.heic',
      ),
      platformDecode: (bytes, maxSourcePixels, {fit}) async =>
          throw const SourceImageTooLargeException(),
    );

    expect(result.outcome, ImageEncodeOutcome.tooLarge);
  });

  test('a JPEG stays with package:image and never reaches the platform '
      'codec', () async {
    var called = false;
    final result = await encodeStoredImage(
      ImageEncodeRequest.fromBytes(
        bytes: _jpeg(300, 200),
        spec: ImageEncodeSpec.certificationCard,
        declaredName: 'card.jpg',
      ),
      platformDecode: (bytes, maxSourcePixels, {fit}) async {
        called = true;
        return _pixels(1, 1);
      },
    );

    expect(called, isFalse);
    expect(result.outcome, ImageEncodeOutcome.encoded);
  });

  group('a photo built on TIFF', () {
    /// Stands for a camera RAW: package:image reads one as the small
    /// picture it opens with, here 8 x 6 and grey.
    Uint8List raw() {
      final preview = img.Image(width: 8, height: 6);
      img.fill(preview, color: img.ColorRgb8(128, 128, 128));
      return Uint8List.fromList(img.encodeTiff(preview));
    }

    ImageEncodeRequest request(
      Uint8List bytes, {
      Rect? crop,
      ImageEncodeSpec spec = ImageEncodeSpec.avatar,
    }) =>
        ImageEncodeRequest.fromBytes(bytes: bytes, spec: spec, cropRect: crop);

    // The right half of a 4000 x 3000 photo, which is all blue.
    const crop = Rect.fromLTWH(2000, 1000, 2000, 2000);

    test('is cropped from the photo the platform codec shows, never from '
        'its small preview', () async {
      final result = await encodeStoredImage(
        request(raw(), crop: crop),
        platformDecode: (bytes, maxSourcePixels, {fit}) async {
          final scale = decodeFitScale(fit!.edge, fit.crop!);
          return _halves((4000 * scale).round(), (3000 * scale).round());
        },
      );

      expect(result.outcome, ImageEncodeOutcome.encoded);
      final stored = img.decodeJpg(result.bytes!)!;
      expect((stored.width, stored.height), (512, 512));
      final centre = stored.getPixel(256, 256);
      expect(centre.b, greaterThan(200));
      expect(centre.r, lessThan(60));
    });

    test('is not cropped from the preview when the platform codec '
        'fails', () async {
      final result = await encodeStoredImage(
        request(raw(), crop: crop),
        platformDecode: (bytes, maxSourcePixels, {fit}) async =>
            throw Exception('out of memory'),
      );

      expect(result.outcome, ImageEncodeOutcome.undecodable);
    });

    test('is left to package:image without a crop, which turns it upright as '
        'its tag says', () async {
      // Windows reads a TIFF's pixels but not the tag that turns them.
      final scan = img.Image(width: 60, height: 40);
      scan.exif.imageIfd.orientation = 6;
      final result = await encodeStoredImage(
        request(
          Uint8List.fromList(img.encodeTiff(scan)),
          spec: ImageEncodeSpec.certificationCard,
        ),
        platformDecode: (bytes, maxSourcePixels, {fit}) async =>
            _pixels(60, 40),
      );

      expect(result.outcome, ImageEncodeOutcome.encoded);
      final stored = img.decodeJpg(result.bytes!)!;
      expect((stored.width, stored.height), (40, 60));
    });

    for (final (camera, head) in [
      ('Olympus', 'IIRO'),
      ('Panasonic', 'IIU\x00'),
      ('Nikon', 'MM\x00*'),
      ('Fujifilm', 'FUJIFILMCCD-RAW '),
    ]) {
      test('or a RAW of its own kind ($camera) goes to the platform codec '
          'too', () async {
        final result = await encodeStoredImage(
          request(
            Uint8List.fromList([...head.codeUnits, 0, 0, 0, 0]),
            crop: crop,
          ),
          platformDecode: (bytes, maxSourcePixels, {fit}) async =>
              _pixels(1024, 768),
        );

        expect(result.outcome, ImageEncodeOutcome.encoded);
      });
    }
  });

  test('decoded pixels honour a crop chosen in the upright preview', () {
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: _heicHead(),
        spec: ImageEncodeSpec.avatar,
        cropRect: const Rect.fromLTWH(100, 50, 200, 200),
      ).withDecodedPixels(_pixels(800, 600)),
    );

    expect(result.outcome, ImageEncodeOutcome.encoded);
    final stored = img.decodeJpg(result.bytes!)!;
    expect(stored.width, 200);
    expect(stored.height, 200);
  });

  test('decoded pixels over the pixel cap are refused', () {
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: _heicHead(),
        spec: ImageEncodeSpec.avatar,
        maxSourcePixels: 100,
      ).withDecodedPixels(_pixels(20, 20)),
    );

    expect(result.outcome, ImageEncodeOutcome.tooLarge);
  });

  test('decoded pixels shorter than their dimensions are undecodable, not '
      'a throw', () {
    final short = _pixels(10, 10);
    final result = runImageEncodeRequest(
      ImageEncodeRequest.fromBytes(
        bytes: _heicHead(),
        spec: ImageEncodeSpec.avatar,
      ).withDecodedPixels((rgba: short.rgba, width: 20, height: 20)),
    );

    expect(result.outcome, ImageEncodeOutcome.undecodable);
  });

  test('isIsoMediaImage spots the ftyp box and nothing else', () {
    expect(isIsoMediaImage(_heicHead()), isTrue);
    expect(isIsoMediaImage(_jpeg(4, 4)), isFalse);
    expect(isIsoMediaImage(Uint8List.fromList([0, 0, 0])), isFalse);
  });

  group('decodeWithPlatformCodec', () {
    test('returns the straight RGBA pixels of an image the engine '
        'reads', () async {
      final pixels = await decodeWithPlatformCodec(_png(40, 20), 1000);

      expect(pixels.width, 40);
      expect(pixels.height, 20);
      expect(pixels.rgba, hasLength(40 * 20 * 4));
      expect(pixels.rgba.sublist(0, 4), [10, 200, 40, 255]);
    });

    test('refuses a source over the pixel cap before decoding it', () {
      expect(
        decodeWithPlatformCodec(_png(40, 20), 799),
        throwsA(isA<SourceImageTooLargeException>()),
      );
    });

    test('shrinks the longest edge to a fit', () async {
      final pixels = await decodeWithPlatformCodec(
        _png(300, 150),
        1000000,
        fit: (edge: 100, shortest: false, crop: null),
      );

      expect(pixels.width, 100);
      expect(pixels.height, 50);
      expect(pixels.rgba, hasLength(100 * 50 * 4));
    });

    test('shrinks the shortest edge to a fit that asks for it', () async {
      final pixels = await decodeWithPlatformCodec(
        _png(300, 150),
        1000000,
        fit: (edge: 50, shortest: true, crop: null),
      );

      expect(pixels.width, 100);
      expect(pixels.height, 50);
    });

    test('shrinks a crop\'s longest side to a fit, the source with '
        'it', () async {
      final pixels = await decodeWithPlatformCodec(
        _png(300, 150),
        1000000,
        // Square, but the crop is measured rather than the shortest edge.
        fit: (edge: 50, shortest: true, crop: 100.0),
      );

      expect(pixels.width, 150);
      expect(pixels.height, 75);
    });

    test('never enlarges a source already within its fit', () async {
      final pixels = await decodeWithPlatformCodec(
        _png(300, 150),
        1000000,
        fit: (edge: 2000, shortest: false, crop: null),
      );

      expect(pixels.width, 300);
      expect(pixels.height, 150);
    });

    test('caps the source, not the shrunk decode', () {
      expect(
        decodeWithPlatformCodec(
          _png(300, 150),
          1000,
          fit: (edge: 10, shortest: false, crop: null),
        ),
        throwsA(isA<SourceImageTooLargeException>()),
      );
    });

    test('throws on bytes the engine cannot read', () {
      expect(
        decodeWithPlatformCodec(Uint8List.fromList([1, 2, 3, 4, 5]), 1000),
        throwsA(isNot(isA<SourceImageTooLargeException>())),
      );
    });
  });
}
