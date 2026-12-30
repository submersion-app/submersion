import 'dart:typed_data';
import 'dart:ui' as ui;

/// Pixels an image codec has already decoded: straight (unpremultiplied)
/// RGBA, four bytes a pixel, turned upright by the codec as it read them.
typedef DecodedPixels = ({Uint8List rgba, int width, int height});

/// How far a decode may shrink its source: until the length it measures is
/// [edge] pixels. It measures [crop] when one is given (the longest side of
/// the region the encode keeps, in full-size source pixels), otherwise the
/// source's shortest edge when [shortest] is set (the side of the centred
/// square a square spec keeps), or its longest. A source already within it
/// is never enlarged.
typedef DecodeFit = ({int edge, bool shortest, double? crop});

/// The factor a decode shrinks by to bring a [measured] length to [edge]
/// pixels: 1 when it is already within it.
double decodeFitScale(int edge, double measured) =>
    measured > edge ? edge / measured : 1;

/// Decodes encoded image [bytes] to [DecodedPixels], shrunk to [fit] when
/// one is given and at full size otherwise. Throws
/// [SourceImageTooLargeException] when the source has more than
/// [maxSourcePixels] pixels, and anything else when it cannot read them.
typedef PlatformImageDecoder =
    Future<DecodedPixels> Function(
      Uint8List bytes,
      int maxSourcePixels, {
      DecodeFit? fit,
    });

/// The source declares more pixels than the caller will decode.
class SourceImageTooLargeException implements Exception {
  const SourceImageTooLargeException();

  @override
  String toString() => 'SourceImageTooLargeException';
}

/// Whether [bytes] are an ISO media file (an `ftyp` box at offset 4): HEIC,
/// HEIF and AVIF among the images. package:image owns no decoder for any of
/// them, and its generic probe could take their bytes for another format.
bool isIsoMediaImage(Uint8List bytes) {
  const ftyp = [0x66, 0x74, 0x79, 0x70];
  if (bytes.length < 8) return false;
  for (var i = 0; i < ftyp.length; i++) {
    if (bytes[4 + i] != ftyp[i]) return false;
  }
  return true;
}

/// Whether [bytes] are a TIFF or a camera RAW: one built on TIFF, known by
/// its byte-order mark (DNG, NEF, CR2, ARW, ORF, RW2), or Fujifilm's own
/// RAF. package:image reads such a RAW as the small preview it opens with, or
/// not at all, where the platforms that show it read the photo itself.
bool isTiffOrRawImage(Uint8List bytes) {
  bool startsWith(String mark) {
    if (bytes.length < mark.length) return false;
    for (var i = 0; i < mark.length; i++) {
      if (bytes[i] != mark.codeUnitAt(i)) return false;
    }
    return true;
  }

  return startsWith('II') || startsWith('MM') || startsWith('FUJIFILM');
}

/// The production [PlatformImageDecoder]: the engine's image codecs, which
/// hand formats package:image cannot read (HEIC on Android 9+ and Apple
/// platforms) to the platform's own decoder (issue #5790).
///
/// Must run on the root isolate, where the engine lives. Without a [fit]
/// the pixels come back at full size. With one the codec shrinks the source
/// as it reads it, so a 48 MP HEIC bound for a 2000 px card or a 512 px
/// avatar crop is never held at full size.
///
/// The native engines read the source's size from its header, so a source
/// over [maxSourcePixels] is refused before any pixel is decoded. The web
/// engine decodes the first frame at full size before it reports the size,
/// so there the cap refuses the result after the browser has decoded it.
Future<DecodedPixels> decodeWithPlatformCodec(
  Uint8List bytes,
  int maxSourcePixels, {
  DecodeFit? fit,
}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  var tooLarge = false;
  // instantiateImageCodecWithSize rather than ImageDescriptor: on the web an
  // ImageDescriptor's width and height throw for an encoded image. It also
  // disposes the buffer itself.
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      if (width * height > maxSourcePixels) {
        tooLarge = true;
        // Decode next to nothing: the result is refused either way. (On the
        // web the full decode has already happened by now.)
        return const ui.TargetImageSize(width: 1, height: 1);
      }
      return _fitted(width, height, fit);
    },
  );
  ui.Image? image;
  try {
    if (tooLarge) throw const SourceImageTooLargeException();
    image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (data == null) {
      throw StateError('the decoded image has no pixel data');
    }
    return (
      rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      width: image.width,
      height: image.height,
    );
  } finally {
    image?.dispose();
    codec.dispose();
  }
}

/// Whether the engine's image codecs can read [bytes], for a caller about to
/// show them. Decoded small, which reads the same file for less memory.
/// Never throws.
Future<bool> platformCodecReads(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 32);
    try {
      (await codec.getNextFrame()).image.dispose();
    } finally {
      codec.dispose();
    }
    return true;
  } on Object {
    return false;
  }
}

/// The size to decode a [width] x [height] source at to meet [fit].
ui.TargetImageSize _fitted(int width, int height, DecodeFit? fit) {
  if (fit == null) return ui.TargetImageSize(width: width, height: height);
  final measured =
      fit.crop ??
      (fit.shortest
              ? (width < height ? width : height)
              : (width > height ? width : height))
          .toDouble();
  final scale = decodeFitScale(fit.edge, measured);
  if (scale >= 1) return ui.TargetImageSize(width: width, height: height);
  int scaled(int side) {
    final value = (side * scale).round();
    return value < 1 ? 1 : value;
  }

  return ui.TargetImageSize(width: scaled(width), height: scaled(height));
}
