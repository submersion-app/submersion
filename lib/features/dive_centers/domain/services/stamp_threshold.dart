import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:submersion/features/dive_centers/domain/services/stamp_mask.dart';

/// How far the diver's ink setting moves the threshold at either end, in
/// paper-relative brightness.
const double _adjustSpan = 0.15;

/// Ink and paper must differ by at least this much, in paper-relative
/// brightness, for a photo to hold a stamp at all.
const double _minContrast = 0.25;

/// Ink covering less than this share of the photo is noise, more than
/// [_maxInkShare] is a photo of something other than a stamp on paper.
const double _minInkShare = 0.0005;
const double _maxInkShare = 0.6;

/// The ink found in a stamp photo.
class StampInk {
  const StampInk({required this.mask, required this.colour});

  /// Which pixels are ink.
  final StampMask mask;

  /// The ink's colour as an opaque ARGB value, as it would look on evenly lit
  /// white paper.
  final int colour;
}

/// The ink in [image], or null when it holds no stamp.
///
/// The paper's brightness is estimated per block (its light end, then the
/// brightest of the neighbouring blocks, so a block inside a thick stroke
/// still sees paper) and each pixel is measured against it, which takes out
/// uneven light. A light one-pixel blur then takes out the photo's grain, so
/// the outline follows the ink rather than sensor noise. Otsu's method splits
/// ink from paper; [inkAdjust], from -1 (lighter) to 1 (bolder), moves that
/// split. Specks smaller than the area limit are dropped and pinholes of that
/// size filled.
StampInk? readInk(img.Image image, {double inkAdjust = 0}) {
  final w = image.width, h = image.height;
  final (:norm, :paper) = _againstPaper(_luminance(image), w, h);
  final smooth = _blur121(norm, w, h);

  final histogram = List<int>.filled(256, 0);
  for (final v in smooth) {
    histogram[(v * 255).round()]++;
  }
  final split = _otsu(histogram, smooth.length);
  if (split == null) return null;

  var below = 0;
  var sumBelow = 0.0, sumAbove = 0.0;
  for (var i = 0; i < 256; i++) {
    if (i <= split) {
      below += histogram[i];
      sumBelow += i * histogram[i];
    } else {
      sumAbove += i * histogram[i];
    }
  }
  final above = smooth.length - below;
  if (below == 0 || above == 0) return null;
  final contrast = (sumAbove / above - sumBelow / below) / 255;
  final share = below / smooth.length;
  if (contrast < _minContrast || share < _minInkShare || share > _maxInkShare) {
    return null;
  }

  final level = ((split + 0.5) / 255 + inkAdjust.clamp(-1, 1) * _adjustSpan)
      .clamp(0.02, 0.98);
  final mask = StampMask.blank(w, h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (smooth[y * w + x] < level) mask.set(x, y);
    }
  }
  _despeckle(mask, math.max(6, w * h ~/ 50000));
  if (mask.inkCount == 0) return null;
  return StampInk(
    mask: mask,
    colour: _inkColour(image, mask, norm: norm, paper: paper),
  );
}

/// The median colour of the ink's core: the darker half of the ink pixels,
/// so the soft edge where ink thins into paper does not wash it out. Each
/// pixel is first divided by the paper's brightness around it, so dim or
/// uneven light does not darken the ink.
int _inkColour(
  img.Image image,
  StampMask mask, {
  required Float32List norm,
  required Float32List paper,
}) {
  final w = mask.width;
  final inkLevels = <double>[];
  for (var i = 0; i < norm.length; i++) {
    if (mask.at(i % w, i ~/ w)) inkLevels.add(norm[i]);
  }
  if (inkLevels.isEmpty) return 0xFF000000;
  final core = (inkLevels..sort())[inkLevels.length ~/ 2];

  final r = <int>[], g = <int>[], b = <int>[];
  final stride = math.max(1, (inkLevels.length / 100000).ceil());
  var seen = 0;
  for (var i = 0; i < norm.length; i++) {
    final x = i % w, y = i ~/ w;
    if (!mask.at(x, y) || norm[i] > core || seen++ % stride != 0) continue;
    final p = image.getPixel(x, y);
    final light = math.max(paper[i], 0.02);
    r.add((p.r / light).round().clamp(0, 255));
    g.add((p.g / light).round().clamp(0, 255));
    b.add((p.b / light).round().clamp(0, 255));
  }
  int median(List<int> v) => (v..sort())[v.length ~/ 2];
  return 0xFF000000 | median(r) << 16 | median(g) << 8 | median(b);
}

/// [values] blurred once with the kernel 1-2-1 across and down.
Float32List _blur121(Float32List values, int w, int h) {
  final across = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final l = values[y * w + math.max(0, x - 1)];
      final r = values[y * w + math.min(w - 1, x + 1)];
      across[y * w + x] = (l + 2 * values[y * w + x] + r) / 4;
    }
  }
  final out = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final u = across[math.max(0, y - 1) * w + x];
      final d = across[math.min(h - 1, y + 1) * w + x];
      out[y * w + x] = (u + 2 * across[y * w + x] + d) / 4;
    }
  }
  return out;
}

Float32List _luminance(img.Image image) {
  final out = Float32List(image.width * image.height);
  var i = 0;
  for (final p in image) {
    out[i++] = img.getLuminanceRgb(p.r, p.g, p.b) / 255;
  }
  return out;
}

/// Each pixel's brightness as a share of the paper's around it, 0 to 1, and
/// the paper's brightness at each pixel.
({Float32List norm, Float32List paper}) _againstPaper(
  Float32List lum,
  int w,
  int h,
) {
  final block = math.max(16, (math.max(w, h) / 8).ceil());
  final cols = (w / block).ceil(), rows = (h / block).ceil();

  final light = Float32List(cols * rows);
  for (var by = 0; by < rows; by++) {
    for (var bx = 0; bx < cols; bx++) {
      final hist = List<int>.filled(256, 0);
      var n = 0;
      for (var y = by * block; y < math.min(h, (by + 1) * block); y++) {
        for (var x = bx * block; x < math.min(w, (bx + 1) * block); x++) {
          hist[(lum[y * w + x] * 255).round()]++;
          n++;
        }
      }
      var acc = 0, bin = 255;
      for (var i = 0; i < 256; i++) {
        acc += hist[i];
        if (acc >= n * 0.9) {
          bin = i;
          break;
        }
      }
      light[by * cols + bx] = bin / 255;
    }
  }

  final paper = Float32List(cols * rows);
  for (var by = 0; by < rows; by++) {
    for (var bx = 0; bx < cols; bx++) {
      var best = 0.0;
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final x = bx + dx, y = by + dy;
          if (x < 0 || y < 0 || x >= cols || y >= rows) continue;
          best = math.max(best, light[y * cols + x]);
        }
      }
      paper[by * cols + bx] = best;
    }
  }

  double paperAt(int x, int y) {
    final fx = ((x + 0.5) / block - 0.5).clamp(0.0, cols - 1.0);
    final fy = ((y + 0.5) / block - 0.5).clamp(0.0, rows - 1.0);
    final x0 = fx.floor(), y0 = fy.floor();
    final x1 = math.min(x0 + 1, cols - 1), y1 = math.min(y0 + 1, rows - 1);
    final tx = fx - x0, ty = fy - y0;
    final top = paper[y0 * cols + x0] * (1 - tx) + paper[y0 * cols + x1] * tx;
    final bottom =
        paper[y1 * cols + x0] * (1 - tx) + paper[y1 * cols + x1] * tx;
    return top * (1 - ty) + bottom * ty;
  }

  final norm = Float32List(w * h);
  final paperOut = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = math.max(paperAt(x, y), 0.02);
      paperOut[y * w + x] = p;
      norm[y * w + x] = (lum[y * w + x] / p).clamp(0.0, 1.0);
    }
  }
  return (norm: norm, paper: paperOut);
}

/// The bin at and below which Otsu's method puts the dark class, or null
/// when the histogram has a single level.
int? _otsu(List<int> histogram, int total) {
  var sum = 0.0;
  for (var i = 0; i < 256; i++) {
    sum += i * histogram[i];
  }
  var sumB = 0.0, weightB = 0, best = -1.0;
  int? split;
  for (var t = 0; t < 255; t++) {
    weightB += histogram[t];
    if (weightB == 0) continue;
    final weightF = total - weightB;
    if (weightF == 0) break;
    sumB += t * histogram[t];
    final meanB = sumB / weightB, meanF = (sum - sumB) / weightF;
    final between = weightB * weightF * (meanB - meanF) * (meanB - meanF);
    if (between > best) {
      best = between;
      split = t;
    }
  }
  return split;
}

/// Drops ink areas smaller than [minArea] and fills paper areas of that size
/// that do not reach the edge. Areas are 4-connected, as the tracer's rings
/// are.
void _despeckle(StampMask mask, int minArea) {
  final w = mask.width, h = mask.height;
  final seen = Uint8List(w * h);
  for (var start = 0; start < w * h; start++) {
    if (seen[start] != 0) continue;
    final ink = mask.at(start % w, start ~/ w);
    final area = <int>[];
    var touchesEdge = false;
    final queue = Queue<int>()..add(start);
    seen[start] = 1;
    while (queue.isNotEmpty) {
      final i = queue.removeFirst();
      area.add(i);
      final x = i % w, y = i ~/ w;
      if (x == 0 || y == 0 || x == w - 1 || y == h - 1) touchesEdge = true;
      for (final (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]) {
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
        final j = ny * w + nx;
        if (seen[j] != 0 || mask.at(nx, ny) != ink) continue;
        seen[j] = 1;
        queue.add(j);
      }
    }
    if (area.length >= minArea) continue;
    if (ink) {
      for (final i in area) {
        mask.clear(i % w, i ~/ w);
      }
    } else if (!touchesEdge) {
      for (final i in area) {
        mask.set(i % w, i ~/ w);
      }
    }
  }
}
