import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:submersion/features/dive_centers/domain/services/stamp_mask.dart';
import 'package:submersion/features/dive_centers/domain/services/stamp_paper.dart';
import 'package:submersion/features/dive_centers/domain/services/stamp_paper_lines.dart';

/// How far the diver's ink setting moves the threshold at either end, in
/// paper-relative brightness.
const double _adjustSpan = 0.15;

/// Ink and paper must differ by at least this much, in paper-relative
/// brightness, for a photo to hold a stamp at all.
const double _minContrast = 0.12;

/// Ink covering less than this share of the photo is noise. More than
/// [_maxInkShare] leaves no paper to measure it against; a solid block with
/// white letters, cropped close, comes to about nine tenths.
const double _minInkShare = 0.0005;
const double _maxInkShare = 0.95;

/// A photo with a side shorter than this, in pixels, is too small to show a
/// stamp.
const int _minSide = 16;

/// How far from the split between ink and paper toward the ink's own darkness
/// a mark must go to be a printed dot rather than a speck on the paper. A
/// full stop is ink through and through; dirt and grain barely pass the
/// split.
const double _dotDepth = 0.75;

/// The ink found in a stamp photo.
class StampInk {
  const StampInk({
    required this.mask,
    required this.colour,
    this.paperLines = 0,
  });

  /// Which pixels are ink.
  final StampMask mask;

  /// The ink's colour as an opaque ARGB value, as it would look on evenly lit
  /// white paper.
  final int colour;

  /// How many lines printed on the paper were found under the stamp
  /// ([findPaperLines]), whether or not they were taken out.
  final int paperLines;
}

/// The ink in [image], or null when it holds no stamp. When taking the paper
/// lines out leaves nothing, the mask is empty and the lines are counted.
///
/// Each pixel is measured against the paper's colour around it
/// ([paperColour], [paperLikeness]), which takes out uneven and tinted
/// light and finds a light ink by its colour as well as its darkness. A
/// light one-pixel blur then takes out the photo's grain, so the outline
/// follows the ink rather than sensor noise. Otsu's method splits ink from
/// paper; [inkAdjust], from -1 (lighter) to 1 (bolder), moves that split.
/// Lines printed on the paper are found, and taken out unless
/// [removePaperLines] is off. Specks are then dropped and pinholes filled
/// ([_despeckle]).
StampInk? readInk(
  img.Image image, {
  double inkAdjust = 0,
  bool removePaperLines = true,
}) {
  final w = image.width, h = image.height;
  if (math.min(w, h) < _minSide) return null;
  final photo = StampChannels.of(image);
  final paper = paperColour(photo);
  final norm = paperLikeness(photo, paper);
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
  final lines = findPaperLines(
    mask,
    photo: photo,
    paper: paper,
    norm: norm,
    remove: removePaperLines,
  );
  _despeckle(
    mask,
    smooth,
    minArea: math.max(6, w * h ~/ 50000),
    dark: level - _dotDepth * (level - _medianBelow(smooth, level)),
  );
  // Nothing left but paper lines were found: the caller hears of them, so
  // the diver can have them back.
  if (mask.inkCount == 0 && lines.count == 0) return null;
  return StampInk(
    mask: mask,
    colour: _inkColour(
      photo,
      mask,
      norm: norm,
      paper: paper,
      skip: lines.bands,
    ),
    paperLines: lines.count,
  );
}

/// The median colour of the ink's core: the stronger half of the ink
/// pixels, so the soft edge where ink thins into paper does not wash it out.
/// Each channel is first divided by the paper's under it, so dim, uneven or
/// tinted light does not change the ink. Pixels on paper lines ([skip])
/// are left out, unless the stamp is nothing but them.
int _inkColour(
  StampChannels photo,
  StampMask mask, {
  required Float32List norm,
  required PaperColour paper,
  StampMask? skip,
}) {
  final w = mask.width;
  bool counts(int i) {
    final x = i % w, y = i ~/ w;
    return mask.at(x, y) && !(skip?.at(x, y) ?? false);
  }

  var any = false;
  for (var i = 0; i < norm.length && !any; i++) {
    any = counts(i);
  }
  if (!any && skip != null) {
    return _inkColour(photo, mask, norm: norm, paper: paper);
  }
  final inkLevels = <double>[];
  for (var i = 0; i < norm.length; i++) {
    if (counts(i)) inkLevels.add(norm[i]);
  }
  if (inkLevels.isEmpty) return 0xFF000000;
  final core = (inkLevels..sort())[inkLevels.length ~/ 2];

  final r = <int>[], g = <int>[], b = <int>[];
  final stride = math.max(1, (inkLevels.length / 100000).ceil());
  var seen = 0;
  for (var i = 0; i < norm.length; i++) {
    if (!counts(i) || norm[i] > core || seen++ % stride != 0) {
      continue;
    }
    r.add((photo.r[i] / paper.r[i]).round().clamp(0, 255));
    g.add((photo.g[i] / paper.g[i]).round().clamp(0, 255));
    b.add((photo.b[i] / paper.b[i]).round().clamp(0, 255));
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

/// The median of the [values] below [level], or [level] when there are none.
double _medianBelow(Float32List values, double level) {
  final histogram = List<int>.filled(256, 0);
  var total = 0;
  for (final v in values) {
    if (v >= level) continue;
    histogram[(v * 255).round()]++;
    total++;
  }
  var seen = 0;
  for (var i = 0; i < 256; i++) {
    seen += histogram[i];
    if (total > 0 && seen * 2 >= total) return i / 255;
  }
  return level;
}

/// Drops ink areas smaller than [minArea] and fills paper areas of that size
/// that do not reach the edge. Areas are 4-connected, as the tracer's rings
/// are.
///
/// A full stop, or the dot of an i, in small lettering is smaller than that
/// too. An ink area down to an eighth of [minArea] stays when it holds a
/// pixel of [smooth] at or below [dark] and lies next to a larger area, as a
/// dot does to its letters.
void _despeckle(
  StampMask mask,
  Float32List smooth, {
  required int minArea,
  required double dark,
}) {
  final w = mask.width, h = mask.height;
  final minDot = math.max(6, minArea ~/ 8);
  final dots = <List<int>>[];
  final large = Uint8List(w * h);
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
    if (area.length >= minArea) {
      if (ink) {
        for (final i in area) {
          large[i] = 1;
        }
      }
      continue;
    }
    if (ink) {
      if (area.length >= minDot && area.any((i) => smooth[i] <= dark)) {
        dots.add(area);
        continue;
      }
      for (final i in area) {
        mask.clear(i % w, i ~/ w);
      }
    } else if (!touchesEdge) {
      for (final i in area) {
        mask.set(i % w, i ~/ w);
      }
    }
  }

  // A hundredth of the photo: wider than the gap between a dot and its
  // letters in any lettering small enough to have dots this size.
  final reach = math.max(4, math.max(w, h) ~/ 100);
  for (final dot in dots) {
    if (_isNear(large, dot, w, h, reach)) continue;
    for (final i in dot) {
      mask.clear(i % w, i ~/ w);
    }
  }
}

/// Whether any pixel set in [large] lies within [reach] of the box around
/// [area].
bool _isNear(Uint8List large, List<int> area, int w, int h, int reach) {
  var left = w, top = h, right = 0, bottom = 0;
  for (final i in area) {
    left = math.min(left, i % w);
    right = math.max(right, i % w);
    top = math.min(top, i ~/ w);
    bottom = math.max(bottom, i ~/ w);
  }
  for (
    var y = math.max(0, top - reach);
    y <= math.min(h - 1, bottom + reach);
    y++
  ) {
    for (
      var x = math.max(0, left - reach);
      x <= math.min(w - 1, right + reach);
      x++
    ) {
      if (large[y * w + x] != 0) return true;
    }
  }
  return false;
}
