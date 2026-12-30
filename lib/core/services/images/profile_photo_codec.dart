import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/core/services/images/platform_image_decoder.dart';
import 'package:submersion/core/services/images/transparent_backing.dart';

/// How a stored image blob is bounded.
///
/// Sizing is enforced HERE, in Dart, and never through `ImagePicker`'s
/// `maxWidth` / `maxHeight` / `imageQuality`: those arguments are silently
/// ignored by image_picker_macos, image_picker_windows and image_picker_linux,
/// so a desktop pick would enter the database at full size and ride into every
/// sync changeset as base64.
@immutable
class ImageEncodeSpec {
  const ImageEncodeSpec({
    required this.maxDimension,
    required this.jpegQuality,
    required this.square,
    this.contrastBacking = false,
    this.interpolation = img.Interpolation.nearest,
  });

  /// Longest edge of the output, in pixels. A source already within this is
  /// never upscaled.
  final int maxDimension;

  final int jpegQuality;

  /// When true the output is cropped to a square before resizing, so every
  /// avatar render site can assume a 1:1 aspect and never letterbox.
  final bool square;

  /// When true, a source with transparency is stored on a dark or light
  /// backing chosen by [backingForImage] rather than the encoder's white, so
  /// a white logo on a transparent background keeps its contrast (#5153).
  final bool contrastBacking;

  /// How a source larger than [maxDimension] is scaled down.
  final img.Interpolation interpolation;

  /// Profile photo for a diver or buddy: 512x512, roughly 50-80 KB. The
  /// largest avatar in the app draws at radius 50, so 300 physical pixels at
  /// 3x. 512 is deliberate headroom for a future enlarged view, since the
  /// source is discarded at pick time and re-encoding upward is impossible.
  static const avatar = ImageEncodeSpec(
    maxDimension: 512,
    jpegQuality: 85,
    square: true,
    contrastBacking: true,
  );

  /// A dive center's stamp, before it is traced into an SVG (issue #6013):
  /// larger and finer than the logo, so the stamp's small text keeps its
  /// strokes, and scaled down by averaging, since picking single pixels
  /// makes thin strokes ragged and carries the photo's grain into the trace.
  /// Not forced square: a wide stamp is kept whole. No contrast backing: a
  /// stamp is ink on paper, so any transparency is paper and stays white.
  /// Never stored; the vectorizer keeps only the SVG.
  static const stampSource = ImageEncodeSpec(
    maxDimension: 1600,
    jpegQuality: 92,
    square: false,
    interpolation: img.Interpolation.average,
  );

  /// Certification card face. Card text must stay readable, so the ceiling is
  /// higher and the source aspect ratio is preserved.
  static const certificationCard = ImageEncodeSpec(
    maxDimension: 2000,
    jpegQuality: 85,
    square: false,
  );
}

/// One encode job, sendable to an isolate.
@immutable
class ImageEncodeRequest {
  const ImageEncodeRequest.fromBytes({
    required this.bytes,
    required this.spec,
    this.cropRect,
    this.declaredName,
    this.transparentBacking,
    this.maxSourcePixels = defaultMaxSourcePixels,
  }) : pixels = null;

  ImageEncodeRequest._decoded(
    ImageEncodeRequest source,
    DecodedPixels this.pixels,
    double cropScale,
  ) : bytes = Uint8List(0),
      spec = source.spec,
      cropRect = _scaleRect(source.cropRect, cropScale),
      declaredName = source.declaredName,
      transparentBacking = source.transparentBacking,
      maxSourcePixels = source.maxSourcePixels;

  /// This request with its source already decoded to [pixels], which the
  /// encode then uses in place of decoding [bytes]. [cropScale] is the factor
  /// the decode shrank the source by: [cropRect], in full-size source pixels,
  /// is scaled by it so it keeps the same region of [pixels]. The encoded
  /// bytes are dropped, so they do not cross to the isolate a second time.
  ImageEncodeRequest withDecodedPixels(
    DecodedPixels pixels, {
    double cropScale = 1,
  }) => ImageEncodeRequest._decoded(this, pixels, cropScale);

  static Rect? _scaleRect(Rect? rect, double scale) =>
      rect == null || scale == 1
      ? rect
      : Rect.fromLTRB(
          rect.left * scale,
          rect.top * scale,
          rect.right * scale,
          rect.bottom * scale,
        );

  /// 80 megapixels. Decoding is what allocates, and nothing caps a desktop
  /// pick, so a source beyond this is refused rather than risking an isolate
  /// out-of-memory that would surface as an unexplained failure.
  static const int defaultMaxSourcePixels = 80 * 1000 * 1000;

  final Uint8List bytes;
  final ImageEncodeSpec spec;

  /// Region of the DECODED, orientation-corrected source to keep, in source
  /// pixels. Null means the largest centered square when [ImageEncodeSpec
  /// .square] is set, or the whole image otherwise.
  final Rect? cropRect;

  /// Filename whose extension picks the decoder. package:image's generic
  /// probe tries every format and the permissive ones accept arbitrary bytes,
  /// so pass this whenever the source name is known.
  final String? declaredName;

  /// What transparent pixels are stored on, overriding the automatic choice.
  /// The crop dialog passes the backing it previewed, so the stored avatar
  /// matches what the diver saw. Ignored for an opaque source.
  final Color? transparentBacking;

  final int maxSourcePixels;

  /// The source, already decoded by the platform codec, for a format
  /// package:image cannot read (HEIC). Null for a request decoded from
  /// [bytes].
  final DecodedPixels? pixels;
}

/// What [encodeStoredImage] did.
enum ImageEncodeOutcome {
  /// A JPEG was produced and is in [ImageEncodeResult.bytes].
  encoded,

  /// The source could not be read: by package:image, or for an ISO media
  /// source (HEIC, HEIF, AVIF) by the platform codec.
  undecodable,

  /// The decoded source exceeded [ImageEncodeRequest.maxSourcePixels].
  tooLarge,
}

@immutable
class ImageEncodeResult {
  const ImageEncodeResult(
    this.outcome, {
    this.bytes,
    this.sizeBytes = 0,
    this.error,
  });

  final ImageEncodeOutcome outcome;

  /// The encoded JPEG, non-null only for [ImageEncodeOutcome.encoded].
  final Uint8List? bytes;

  final int sizeBytes;

  /// Why the source could not be decoded, carried as a String rather than
  /// letting the exception cross the isolate boundary and lose the outcome
  /// the caller switches on.
  final String? error;
}

/// Runs [request] on a background isolate.
///
/// An ISO media source (HEIC, HEIF, AVIF) is first decoded here on the root
/// isolate by [platformDecode], since package:image cannot read it and the
/// engine's codecs live only on this isolate (issue #5790). Where the
/// platform has no decoder for it either (HEIC on Windows and Linux) it is
/// reported undecodable, as before.
///
/// So is a TIFF or a camera RAW, whose small preview package:image would
/// take for the photo (issue #6282). Where the platform has no decoder for
/// one, package:image still reads it whole; not a crop, which was framed on
/// the platform's decode and would land elsewhere on the preview.
Future<ImageEncodeResult> encodeStoredImage(
  ImageEncodeRequest request, {
  @visibleForTesting
  PlatformImageDecoder platformDecode = decodeWithPlatformCodec,
}) async {
  final isoMedia = isIsoMediaImage(request.bytes);
  if (request.pixels != null ||
      !(isoMedia || isTiffOrRawImage(request.bytes))) {
    return compute(runImageEncodeRequest, request);
  }
  // The stored image never needs more pixels than the spec keeps, so the
  // codec shrinks the source as it reads it: until the crop's longest side,
  // or with no crop the source edge the spec measures, is the stored edge.
  // A crop rect is in full-size source pixels, so it is scaled by the same
  // factor to keep the region the diver framed.
  final crop = request.cropRect;
  final DecodeFit fit = (
    edge: request.spec.maxDimension,
    shortest: request.spec.square,
    crop: crop?.longestSide,
  );
  final DecodedPixels pixels;
  try {
    pixels = await platformDecode(
      request.bytes,
      request.maxSourcePixels,
      fit: fit,
    );
  } on SourceImageTooLargeException {
    return const ImageEncodeResult(ImageEncodeOutcome.tooLarge);
  } on Object catch (e) {
    if (!isoMedia && crop == null) {
      return compute(runImageEncodeRequest, request);
    }
    return ImageEncodeResult(
      ImageEncodeOutcome.undecodable,
      error: e.toString(),
    );
  }
  return compute(
    runImageEncodeRequest,
    request.withDecodedPixels(
      pixels,
      cropScale: crop == null ? 1 : decodeFitScale(fit.edge, crop.longestSide),
    ),
  );
}

/// The isolate body. Top-level and public so a test can exercise the work
/// itself without paying for an isolate spawn per case.
@visibleForTesting
ImageEncodeResult runImageEncodeRequest(ImageEncodeRequest request) {
  final name = request.declaredName;
  final pixels = request.pixels;
  final img.Image? decoded;
  if (pixels != null) {
    // A buffer shorter than its dimensions claim throws a RangeError here:
    // reported like any unreadable source, never thrown out of the isolate.
    try {
      decoded = img.Image.fromBytes(
        width: pixels.width,
        height: pixels.height,
        bytes: pixels.rgba.buffer,
        bytesOffset: pixels.rgba.offsetInBytes,
        numChannels: 4,
      );
    } catch (e) {
      return ImageEncodeResult(
        ImageEncodeOutcome.undecodable,
        error: e.toString(),
      );
    }
  } else {
    // Any throw, not just an Exception: package:image's format probes read
    // past the end of a short buffer and throw RangeError, an Error, on
    // bytes no decoder owns.
    if (name != null && name.contains('.')) {
      // decodeNamedImage trusts the extension and never falls back, so a
      // file named for the wrong format (a .jpg holding PNG bytes, common
      // in Downloads) is read by its signature instead.
      // An extension package:image does not know is read by signature
      // alone: its generic probe would also try TGA, which accepts loose
      // bytes. A named decoder's failure falls back to the other
      // signatures, never its own format twice: a corrupt card.jpg is
      // decoded once, not twice.
      final namedDecoder = img.findDecoderForNamedImage(name);
      img.Image? named;
      Object? namedError;
      try {
        named = namedDecoder != null
            ? namedDecoder.decode(request.bytes)
            : decodeImageBySignature(request.bytes);
      } catch (e) {
        namedError = e;
      }
      decoded =
          named ??
          (namedDecoder == null
              ? null
              : decodeImageBySignature(
                  request.bytes,
                  skip: namedDecoder.format,
                ));
      if (decoded == null && namedError != null) {
        return ImageEncodeResult(
          ImageEncodeOutcome.undecodable,
          error: namedError.toString(),
        );
      }
    } else {
      try {
        decoded = img.decodeImage(request.bytes);
      } catch (e) {
        return ImageEncodeResult(
          ImageEncodeOutcome.undecodable,
          error: e.toString(),
        );
      }
    }
  }
  if (decoded == null) {
    return const ImageEncodeResult(ImageEncodeOutcome.undecodable);
  }

  if (decoded.width * decoded.height > request.maxSourcePixels) {
    return const ImageEncodeResult(ImageEncodeOutcome.tooLarge);
  }

  // Orientation MUST be resolved before any geometry is applied. The JPEG
  // decoder does no orientation handling, so a portrait phone photo arrives
  // as a sideways buffer carrying exif.orientation = 6. Cropping first would
  // apply a rectangle chosen in the upright preview to a rotated buffer and
  // select the wrong region.
  final upright = img.bakeOrientation(decoded);

  final cropped = _fullColour(_crop(upright, request));

  final longest = cropped.width > cropped.height
      ? cropped.width
      : cropped.height;
  final resized = longest > request.spec.maxDimension
      ? img.copyResize(
          cropped,
          // Width or height only: passing both resizes to exact bounds and
          // distorts the aspect ratio.
          width: cropped.width >= cropped.height
              ? request.spec.maxDimension
              : null,
          height: cropped.height > cropped.width
              ? request.spec.maxDimension
              : null,
          interpolation: request.spec.interpolation,
        )
      : cropped;

  // JPEG has no alpha. Left alone, the encoder blends transparency onto
  // white, which hid a white logo (#5153).
  final backing = resized.hasAlpha
      ? request.transparentBacking ??
            (request.spec.contrastBacking ? backingForImage(resized) : null)
      : null;
  final flattened = backing == null ? resized : _flatten(resized, backing);

  // Re-encoding drops EXIF, so GPS embedded in a gallery or contact photo
  // cannot ride into a blob that syncs to every device and cloud provider.
  final jpeg = Uint8List.fromList(
    img.encodeJpg(flattened, quality: request.spec.jpegQuality),
  );
  return ImageEncodeResult(
    ImageEncodeOutcome.encoded,
    bytes: jpeg,
    sizeBytes: jpeg.length,
  );
}

/// [bytes] decoded by the format their signature names, trying only the
/// formats that carry one, less [skip]. package:image's generic probe also
/// tries TGA, whose probe accepts arbitrary bytes, so it is never the
/// fallback. Null when no signature matches or the matching decoder fails.
///
/// The signatures share no leading bytes, so a probe that throws on a short
/// buffer has nothing a later format could have matched.
@visibleForTesting
img.Image? decodeImageBySignature(Uint8List bytes, {img.ImageFormat? skip}) {
  final decoders = <img.Decoder>[
    img.JpegDecoder(),
    img.PngDecoder(),
    img.GifDecoder(),
    img.WebPDecoder(),
    img.TiffDecoder(),
    img.BmpDecoder(),
  ];
  for (final decoder in decoders) {
    if (decoder.format == skip) continue;
    // Any throw, as above: a probe can read past the end of a short buffer.
    try {
      if (decoder.isValidFile(bytes)) return decoder.decode(bytes);
    } catch (_) {
      return null;
    }
  }
  return null;
}

/// [source] with red, green and blue in each pixel, 8 bits apiece.
///
/// package:image reads the missing green and blue of a greyscale image as 0,
/// so its JPEG encoder turned a greyscale scan's paper red. It also never
/// averages a palette image when scaling it down, and rounds the average of a
/// black and white one back to black or white.
img.Image _fullColour(img.Image source) {
  final isPlain =
      !source.hasPalette &&
      source.numChannels >= 3 &&
      source.format == img.Format.uint8;
  if (isPlain) return source;
  return source.convert(
    format: img.Format.uint8,
    numChannels: source.hasAlpha ? 4 : 3,
  );
}

/// [source] blended over an opaque [backing], as a new RGB image.
///
/// Blended by hand through the normalised pixel accessors, which resolve
/// palettes, 16-bit samples and grey+alpha alike. package:image's own paths
/// do not: its JPEG encoder blends alpha only for pixels with more than 3
/// channels, and compositeImage ignores a 2-channel image's alpha, so a
/// grey+alpha PNG (common for monochrome logos) kept its raw grey.
img.Image _flatten(img.Image source, Color backing) {
  final argb = backing.toARGB32();
  final backR = (argb >> 16) & 0xFF;
  final backG = (argb >> 8) & 0xFF;
  final backB = argb & 0xFF;
  final canvas = img.Image(width: source.width, height: source.height);
  for (final pixel in source) {
    final a = pixel.aNormalized;
    final keep = 1 - a;
    canvas.setPixelRgb(
      pixel.x,
      pixel.y,
      (pixel.rNormalized * 255 * a + backR * keep).round(),
      (pixel.gNormalized * 255 * a + backG * keep).round(),
      (pixel.bNormalized * 255 * a + backB * keep).round(),
    );
  }
  return canvas;
}

img.Image _crop(img.Image source, ImageEncodeRequest request) {
  final rect = request.cropRect;
  if (rect != null) {
    final x = rect.left.round().clamp(0, source.width - 1);
    final y = rect.top.round().clamp(0, source.height - 1);
    final w = rect.width.round().clamp(1, source.width - x);
    final h = rect.height.round().clamp(1, source.height - y);
    return img.copyCrop(source, x: x, y: y, width: w, height: h);
  }

  if (!request.spec.square) return source;

  final side = source.width < source.height ? source.width : source.height;
  return img.copyCrop(
    source,
    x: (source.width - side) ~/ 2,
    y: (source.height - side) ~/ 2,
    width: side,
    height: side,
  );
}
