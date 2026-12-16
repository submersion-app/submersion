import 'dart:typed_data';
import 'dart:ui' as ui;

/// Pixels an image codec has already decoded: straight (unpremultiplied)
/// RGBA, four bytes a pixel, turned upright by the codec as it read them.
typedef DecodedPixels = ({Uint8List rgba, int width, int height});

/// Decodes encoded image [bytes] to [DecodedPixels]. Throws
/// [SourceImageTooLargeException] when the source has more than
/// [maxSourcePixels] pixels, and anything else when it cannot read them.
typedef PlatformImageDecoder =
    Future<DecodedPixels> Function(Uint8List bytes, int maxSourcePixels);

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

/// The production [PlatformImageDecoder]: the engine's image codecs, which
/// hand formats package:image cannot read (HEIC on Android 9+ and Apple
/// platforms) to the platform's own decoder (issue #5790).
///
/// Must run on the root isolate, where the engine lives. The pixels come
/// back at full size, so a crop chosen against the decoded preview (the
/// profile photo crop dialog decodes through the same engine) lines up.
Future<DecodedPixels> decodeWithPlatformCodec(
  Uint8List bytes,
  int maxSourcePixels,
) async {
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
        // Decode next to nothing: the result is refused either way.
        return const ui.TargetImageSize(width: 1, height: 1);
      }
      return ui.TargetImageSize(width: width, height: height);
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
