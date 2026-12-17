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
    final fits = <DecodeFit?>[];
    final result = await encodeStoredImage(
      ImageEncodeRequest.fromBytes(
        bytes: _heicHead(),
        spec: ImageEncodeSpec.certificationCard,
        declaredName: 'card.heic',
      ),
      platformDecode: (bytes, maxSourcePixels, {fit}) async {
        seen.add(bytes);
        fits.add(fit);
        return _pixels(3000, 1500);
      },
    );

    expect(seen, hasLength(1));
    // Uncropped, the card never needs more than its stored ceiling, so the
    // codec decodes no more: a 48 MP HEIC is not held at full size.
    expect(fits, [(edge: 2000, shortest: false)]);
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

    expect(fits, [(edge: 512, shortest: true)]);
  });

  test('a crop chosen in the preview is decoded at full size, so its '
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

    expect(fits, [null]);
    expect(result.outcome, ImageEncodeOutcome.encoded);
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
        fit: (edge: 100, shortest: false),
      );

      expect(pixels.width, 100);
      expect(pixels.height, 50);
      expect(pixels.rgba, hasLength(100 * 50 * 4));
    });

    test('shrinks the shortest edge to a fit that asks for it', () async {
      final pixels = await decodeWithPlatformCodec(
        _png(300, 150),
        1000000,
        fit: (edge: 50, shortest: true),
      );

      expect(pixels.width, 100);
      expect(pixels.height, 50);
    });

    test('never enlarges a source already within its fit', () async {
      final pixels = await decodeWithPlatformCodec(
        _png(300, 150),
        1000000,
        fit: (edge: 2000, shortest: false),
      );

      expect(pixels.width, 300);
      expect(pixels.height, 150);
    });

    test('caps the source, not the shrunk decode', () {
      expect(
        decodeWithPlatformCodec(
          _png(300, 150),
          1000,
          fit: (edge: 10, shortest: false),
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
