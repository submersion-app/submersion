import 'dart:typed_data';
import 'dart:ui';

import 'package:image/image.dart' as img;

/// The backing a mostly dark image with transparency is stored on.
const lightAvatarBacking = Color(0xFFFFFFFF);

/// The backing a mostly light image with transparency is stored on.
const darkAvatarBacking = Color(0xFF121212);

/// Mean luma of the visible pixels above which the content counts as light.
const _lightContentThreshold = 0.6;

/// Share of the image that must be transparent before the backing can turn
/// dark. Below it the backing only shows in slivers, such as a white card's
/// rounded corners, and white keeps those seamless as it always did.
const _darkBackingMinCoverage = 0.15;

/// Pixels sampled per axis at most. Colour statistics need no more, and it
/// keeps the scan cheap for a full-size photo.
const _maxSamplesPerAxis = 128;

/// Picks what an image with transparency is stored on, since JPEG has no
/// alpha channel and the encoder would otherwise blend every transparent
/// pixel onto white. A logo drawn in white on a transparent background was
/// stored white on white that way (issue #5153).
///
/// Returns null when no sampled pixel is translucent: an opaque image needs
/// no backing. Otherwise returns [darkAvatarBacking] when the visible
/// content is mostly light and at least [_darkBackingMinCoverage] of the
/// image is transparent, and [lightAvatarBacking] otherwise. Each pixel's
/// vote is weighted by its alpha, so the colour an exporter left under fully
/// transparent pixels does not count.
///
/// [rgba] is straight (non-premultiplied) RGBA, 4 bytes a pixel, row-major.
/// An empty image needs no backing; a buffer too short for [width] x
/// [height] is an [ArgumentError].
Color? backingForRgba(Uint8List rgba, int width, int height) {
  if (width <= 0 || height <= 0) return null;
  if (rgba.length < width * height * 4) {
    throw ArgumentError.value(
      rgba.length,
      'rgba',
      'holds fewer than $width x $height x 4 bytes',
    );
  }
  final tally = _LumaTally();
  _sample(width, height, (x, y) {
    final i = (y * width + x) * 4;
    tally.add(
      rgba[i] / 255,
      rgba[i + 1] / 255,
      rgba[i + 2] / 255,
      rgba[i + 3] / 255,
    );
  });
  return tally.backing;
}

/// [backingForRgba] for a package:image [image], as the codec holds it.
Color? backingForImage(img.Image image) {
  if (!image.hasAlpha) return null;
  final tally = _LumaTally();
  _sample(image.width, image.height, (x, y) {
    final p = image.getPixel(x, y);
    tally.add(p.rNormalized, p.gNormalized, p.bNormalized, p.aNormalized);
  });
  return tally.backing;
}

void _sample(int width, int height, void Function(int x, int y) visit) {
  // clamp(1, 0) throws, and an empty image has nothing to sample anyway.
  if (width <= 0 || height <= 0) return;
  final stepX = (width / _maxSamplesPerAxis).ceil().clamp(1, width);
  final stepY = (height / _maxSamplesPerAxis).ceil().clamp(1, height);
  for (var y = 0; y < height; y += stepY) {
    for (var x = 0; x < width; x += stepX) {
      visit(x, y);
    }
  }
}

class _LumaTally {
  bool _translucent = false;
  double _weightedLuma = 0;
  double _weight = 0;
  int _count = 0;

  void add(num r, num g, num b, num a) {
    _count++;
    if (a < 1) _translucent = true;
    // Rec. 709 luma on the stored values: a cheap brightness measure that is
    // plenty to tell a white logo from a navy one.
    _weightedLuma += (0.2126 * r + 0.7152 * g + 0.0722 * b) * a;
    _weight += a;
  }

  Color? get backing {
    if (!_translucent) return null;
    if (_weight == 0) return lightAvatarBacking;
    // _weight sums alpha, so what is left of _count is the transparent share.
    final coverage = 1 - _weight / _count;
    return coverage >= _darkBackingMinCoverage &&
            _weightedLuma / _weight > _lightContentThreshold
        ? darkAvatarBacking
        : lightAvatarBacking;
  }
}
