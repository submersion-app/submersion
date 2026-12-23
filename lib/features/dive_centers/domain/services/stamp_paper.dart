import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// A photo's colour channels, 0 to 255, one byte per pixel, row by row.
class StampChannels {
  StampChannels._(this.width, this.height, this.r, this.g, this.b, this.lum);

  factory StampChannels.of(img.Image image) {
    final n = image.width * image.height;
    final r = Uint8List(n), g = Uint8List(n), b = Uint8List(n);
    final lum = Uint8List(n);
    var i = 0;
    for (final p in image) {
      final pr = p.r.toInt().clamp(0, 255);
      final pg = p.g.toInt().clamp(0, 255);
      final pb = p.b.toInt().clamp(0, 255);
      r[i] = pr;
      g[i] = pg;
      b[i] = pb;
      lum[i] = (0.299 * pr + 0.587 * pg + 0.114 * pb).round();
      i++;
    }
    return StampChannels._(image.width, image.height, r, g, b, lum);
  }

  final int width;
  final int height;
  final Uint8List r;
  final Uint8List g;
  final Uint8List b;

  /// Each pixel's brightness, 0 to 255.
  final Uint8List lum;
}

/// The paper's colour under every pixel, each channel 0 to 1.
class PaperColour {
  const PaperColour(this.r, this.g, this.b);

  final Float32List r;
  final Float32List g;
  final Float32List b;
}

/// The colour of the paper under each pixel of [photo].
///
/// The photo is cut into blocks. Each block's paper is the mean colour of
/// its bright pixels, between the 85th and the 97th percentile of
/// brightness: brighter than any ink, below a speck of glare. A block that
/// ink covers almost entirely has no paper to see ([_withoutInkBlocks]). A
/// block that is only a little darker than its neighbours keeps its own, so
/// paper falling off towards an edge is followed rather than measured
/// against the lighter paper beside it.
PaperColour paperColour(StampChannels photo) {
  final w = photo.width, h = photo.height;
  final block = math.max(16, (math.max(w, h) / 12).ceil());
  final cols = (w / block).ceil(), rows = (h / block).ceil();

  final own = List<_BlockPaper>.generate(cols * rows, (k) {
    final bx = k % cols, by = k ~/ cols;
    return _blockPaper(
      photo,
      x0: bx * block,
      y0: by * block,
      x1: math.min(w, (bx + 1) * block),
      y1: math.min(h, (by + 1) * block),
    );
  });

  final chosen = _withoutInkBlocks(own, cols, rows);

  // Between block centres the colour is interpolated; past the outermost
  // centres it is carried on along the same slope, so paper that keeps
  // falling off up to the edge is followed there.
  ({int i0, int i1, double t}) along(int at, int count) {
    final f = (at + 0.5) / block - 0.5;
    if (count == 1) return (i0: 0, i1: 0, t: 0);
    final i0 = f.floor().clamp(0, count - 2);
    return (i0: i0, i1: i0 + 1, t: f - i0);
  }

  final outR = Float32List(w * h), outG = Float32List(w * h);
  final outB = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    final (i0: y0, i1: y1, t: ty) = along(y, rows);
    for (var x = 0; x < w; x++) {
      final (i0: x0, i1: x1, t: tx) = along(x, cols);
      final a = chosen[y0 * cols + x0], b = chosen[y0 * cols + x1];
      final c = chosen[y1 * cols + x0], d = chosen[y1 * cols + x1];
      double mix(double va, double vb, double vc, double vd) =>
          ((va * (1 - tx) + vb * tx) * (1 - ty) +
                  (vc * (1 - tx) + vd * tx) * ty)
              .clamp(0.02, 1.0);
      final i = y * w + x;
      outR[i] = mix(a.r, b.r, c.r, d.r);
      outG[i] = mix(a.g, b.g, c.g, d.g);
      outB[i] = mix(a.b, b.b, c.b, d.b);
    }
  }
  return PaperColour(outR, outG, outB);
}

/// How much like paper each pixel of [photo] is: 1 is paper, 0 is ink that
/// is as dark, or as strongly coloured, as it gets.
///
/// Each channel is divided by the paper's under it, which takes out uneven
/// and tinted light. What is left is measured as a distance from the paper:
/// how much darker the pixel is, and how far its colour leans from the
/// paper's. A light blue ink that glare has washed out to nearly the
/// paper's brightness still leans blue, and glare, lighter than the paper
/// and as grey, does not count.
Float32List paperLikeness(StampChannels photo, PaperColour paper) {
  final n = photo.width * photo.height;
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    final qr = photo.r[i] / 255 / paper.r[i];
    final qg = photo.g[i] / 255 / paper.g[i];
    final qb = photo.b[i] / 255 / paper.b[i];
    final mean = (qr + qg + qb) / 3;
    final dark = math.max(0.0, 1 - mean);
    final lean =
        (qr - mean) * (qr - mean) +
        (qg - mean) * (qg - mean) +
        (qb - mean) * (qb - mean);
    out[i] = (1 - math.sqrt(dark * dark + lean)).clamp(0.0, 1.0);
  }
  return out;
}

/// [own] with every block that ink covers replaced by the paper around it.
///
/// Such a block is much darker than the paper of its neighbourhood, or
/// leans another way ([_BlockPaper.isInkAgainst]); the neighbourhood's paper
/// is the brighter quarter of the blocks around it. A replaced block takes
/// the mean of its neighbours that have paper, and is then the paper that
/// the blocks around it are judged against, so a solid area of ink wider
/// than a block is taken in from its edge inwards.
///
/// A block's first estimate can rest on a neighbour that turns out to be ink
/// too, such as one with a sliver of a white letter in it. The estimates are
/// therefore made anew each round, until paper seen at the edge of a solid
/// stamp has settled over the whole of it.
List<_BlockPaper> _withoutInkBlocks(List<_BlockPaper> own, int cols, int rows) {
  final n = cols * rows;
  final flagged = List<bool>.filled(n, false);
  final estimate = List<_BlockPaper?>.of(own);

  List<_BlockPaper> around(int k) {
    final bx = k % cols, by = k ~/ cols;
    return [
      for (var dy = -1; dy <= 1; dy++)
        for (var dx = -1; dx <= 1; dx++)
          if ((dx != 0 || dy != 0) &&
              bx + dx >= 0 &&
              by + dy >= 0 &&
              bx + dx < cols &&
              by + dy < rows)
            ?estimate[(by + dy) * cols + bx + dx],
    ]..sort((a, b) => a.luminance.compareTo(b.luminance));
  }

  final rounds = 2 * (cols + rows);
  for (var round = 0; round < rounds; round++) {
    for (var k = 0; k < n; k++) {
      if (flagged[k]) continue;
      final near = around(k);
      if (near.isEmpty) continue;
      if (own[k].isInkAgainst(near[(near.length * 3) ~/ 4])) {
        flagged[k] = true;
        estimate[k] = null;
      }
    }
    for (var k = 0; k < n; k++) {
      if (!flagged[k]) continue;
      final near = around(k);
      if (near.isEmpty) continue;
      final paper = near[(near.length * 3) ~/ 4];
      if (!own[k].isInkAgainst(paper)) {
        // It was judged against ink, before paper had come near: a white
        // letter leans away from the ink around it too. The next round judges
        // it again.
        flagged[k] = false;
        estimate[k] = own[k];
        continue;
      }
      estimate[k] = _BlockPaper.mean([
        for (final block in near)
          if (!block.isInkAgainst(paper)) block,
      ]);
    }
  }
  return [for (var k = 0; k < n; k++) estimate[k] ?? own[k]];
}

/// One block's paper colour, each channel 0 to 1.
class _BlockPaper {
  const _BlockPaper(this.r, this.g, this.b, this.luminance);

  /// How much darker than its neighbourhood a block's paper may be and still
  /// be paper: light falling off across one block, not ink.
  static const _maxFalloff = 0.75;

  /// How far a block's colour may lean from its neighbourhood's, as a
  /// distance between brightness-free colours, and still be paper.
  static const _maxLean = 0.08;

  /// The mean colour of [blocks], which is not empty.
  factory _BlockPaper.mean(List<_BlockPaper> blocks) {
    var r = 0.0, g = 0.0, b = 0.0;
    for (final block in blocks) {
      r += block.r;
      g += block.g;
      b += block.b;
    }
    r /= blocks.length;
    g /= blocks.length;
    b /= blocks.length;
    return _BlockPaper(r, g, b, 0.299 * r + 0.587 * g + 0.114 * b);
  }

  final double r;
  final double g;
  final double b;
  final double luminance;

  /// Whether this block's bright pixels are ink rather than paper, judged
  /// against the paper of its neighbourhood, [paper].
  bool isInkAgainst(_BlockPaper paper) {
    if (luminance < paper.luminance * _maxFalloff) return true;
    final m = (r + g + b) / 3, pm = (paper.r + paper.g + paper.b) / 3;
    if (m <= 0 || pm <= 0) return false;
    final dr = r / m - paper.r / pm;
    final dg = g / m - paper.g / pm;
    final db = b / m - paper.b / pm;
    return math.sqrt(dr * dr + dg * dg + db * db) > _maxLean;
  }
}

_BlockPaper _blockPaper(
  StampChannels photo, {
  required int x0,
  required int y0,
  required int x1,
  required int y1,
}) {
  final w = photo.width;
  final hist = List<int>.filled(256, 0);
  var n = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      hist[photo.lum[y * w + x]]++;
      n++;
    }
  }
  int binAt(double share) {
    var acc = 0;
    for (var i = 0; i < 256; i++) {
      acc += hist[i];
      if (acc >= n * share) return i;
    }
    return 255;
  }

  final low = binAt(0.85), high = binAt(0.97);
  var sr = 0, sg = 0, sb = 0, count = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final i = y * w + x;
      final l = photo.lum[i];
      if (l < low || l > high) continue;
      sr += photo.r[i];
      sg += photo.g[i];
      sb += photo.b[i];
      count++;
    }
  }
  if (count == 0) return const _BlockPaper(1, 1, 1, 1);
  final r = sr / count / 255, g = sg / count / 255, b = sb / count / 255;
  return _BlockPaper(r, g, b, 0.299 * r + 0.587 * g + 0.114 * b);
}
