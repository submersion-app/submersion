/// The pixel work of a shared photo's correction. Plain Dart: the browser
/// runs it in the compute worker, which is compiled apart from Flutter
/// (issue #4169), and the installed apps on an isolate.
library;

import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:meta/meta.dart';

import 'package:submersion/features/media/data/services/carried_exif.dart';

/// An image drawn over an exported photo (issue #5143): premultiplied
/// RGBA, [width] by [height] pixels, drawn into the rect at [left], [top]
/// sized [drawWidth] by [drawHeight] in the upright photo's pixels.
class PhotoOverlaySprite {
  const PhotoOverlaySprite({
    required this.rgba,
    required this.width,
    required this.height,
    required this.left,
    required this.top,
    required this.drawWidth,
    required this.drawHeight,
  });

  final Uint8List rgba;
  final int width;
  final int height;
  final double left;
  final double top;
  final double drawWidth;
  final double drawHeight;
}

/// A JPEG of the upright, straight-alpha [rgba] pixels with the colour
/// [matrix] applied and [overlay] drawn over the result, carrying what of
/// [exif] still holds for new pixels ([carriedExif]).
Uint8List correctedJpeg({
  required Uint8List rgba,
  required int width,
  required int height,
  required List<double> matrix,
  img.ExifData? exif,
  List<PhotoOverlaySprite> overlay = const [],
}) {
  // The image copies the pixels it is built from, and the matrix then runs
  // over that copy in place, so the caller's buffer is left alone.
  final image = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: rgba.buffer,
    bytesOffset: rgba.offsetInBytes,
    numChannels: 4,
  );
  final pixels = image.toUint8List();
  applyColorMatrixInPlace(pixels, matrix);
  blendSpritesInPlace(pixels, width, height, overlay);
  final carried = carriedExif(exif);
  if (carried != null) image.exif = carried;
  return Uint8List.fromList(img.encodeJpg(image, quality: 92));
}

/// [correctedJpeg]'s arguments as `ComputeJob.correctedJpeg` takes them:
/// the EXIF, an object, crosses to the worker as the bytes a JPEG holds.
Map<String, Object?> correctedJpegArgs({
  required Uint8List rgba,
  required int width,
  required int height,
  required List<double> matrix,
  img.ExifData? exif,
}) {
  final carried = carriedExif(exif);
  Uint8List? exifBytes;
  if (carried != null) {
    final out = img.OutputBuffer();
    carried.write(out);
    exifBytes = out.getBytes();
  }
  return {
    'rgba': rgba,
    'width': width,
    'height': height,
    'matrix': matrix,
    'exif': exifBytes,
  };
}

/// The other end of [correctedJpegArgs].
Uint8List correctedJpegFromArgs({
  required Uint8List rgba,
  required int width,
  required int height,
  required List<double> matrix,
  required Uint8List? exif,
}) => correctedJpeg(
  rgba: rgba,
  width: width,
  height: height,
  matrix: matrix,
  exif: exif == null
      ? null
      : img.ExifData.fromInputBuffer(img.InputBuffer(exif)),
);

/// Applies the 4x5 colour matrix [m] to every pixel of straight RGBA
/// [rgba], in place (no second full-size buffer), and returns it. Matches
/// `ColorMatrix.applyToPixel`; alpha is left as it is.
Uint8List applyColorMatrixInPlace(Uint8List rgba, List<double> m) {
  int channel(int r, int g, int b, int row) {
    final o = row * 5;
    final v =
        m[o] * r + m[o + 1] * g + m[o + 2] * b + m[o + 3] * 255 + m[o + 4];
    return v.round().clamp(0, 255);
  }

  for (var i = 0; i + 3 < rgba.length; i += 4) {
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    rgba[i] = channel(r, g, b, 0);
    rgba[i + 1] = channel(r, g, b, 1);
    rgba[i + 2] = channel(r, g, b, 2);
  }
  return rgba;
}

/// Draws each of [sprites] over straight RGBA [rgba] ([width] by [height]),
/// in place and in order (issue #5143): each scaled into its rect with
/// bilinear sampling and blended over as premultiplied colour. Pixels a
/// sprite does not reach are left as they are.
@visibleForTesting
void blendSpritesInPlace(
  Uint8List rgba,
  int width,
  int height,
  List<PhotoOverlaySprite> sprites,
) {
  for (final s in sprites) {
    if (s.drawWidth <= 0 || s.drawHeight <= 0) continue;
    final x0 = s.left.floor().clamp(0, width);
    final y0 = s.top.floor().clamp(0, height);
    final x1 = (s.left + s.drawWidth).ceil().clamp(0, width);
    final y1 = (s.top + s.drawHeight).ceil().clamp(0, height);
    final su = s.width / s.drawWidth;
    final sv = s.height / s.drawHeight;
    double texel(int u, int v, int c) =>
        s.rgba[(v * s.width + u) * 4 + c].toDouble();
    for (var y = y0; y < y1; y++) {
      final v = (y + 0.5 - s.top) * sv - 0.5;
      if (v < -0.5 || v > s.height - 0.5) continue;
      final v0 = v.floor().clamp(0, s.height - 1);
      final v1 = (v0 + 1).clamp(0, s.height - 1);
      final fv = (v - v0).clamp(0.0, 1.0);
      for (var x = x0; x < x1; x++) {
        final u = (x + 0.5 - s.left) * su - 0.5;
        if (u < -0.5 || u > s.width - 0.5) continue;
        final u0 = u.floor().clamp(0, s.width - 1);
        final u1 = (u0 + 1).clamp(0, s.width - 1);
        final fu = (u - u0).clamp(0.0, 1.0);
        double sample(int c) =>
            (texel(u0, v0, c) * (1 - fu) + texel(u1, v0, c) * fu) * (1 - fv) +
            (texel(u0, v1, c) * (1 - fu) + texel(u1, v1, c) * fu) * fv;
        final alpha = sample(3);
        if (alpha <= 0) continue;
        final keep = 1 - alpha / 255;
        final at = (y * width + x) * 4;
        for (var c = 0; c < 3; c++) {
          rgba[at + c] = (sample(c) + rgba[at + c] * keep).round().clamp(
            0,
            255,
          );
        }
      }
    }
  }
}
