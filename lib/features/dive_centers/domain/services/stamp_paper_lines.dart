import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:submersion/features/dive_centers/domain/services/stamp_mask.dart';
import 'package:submersion/features/dive_centers/domain/services/stamp_paper.dart';

part 'stamp_paper_line_corners.dart';
part 'stamp_paper_line_follow.dart';
part 'stamp_paper_line_votes.dart';

/// The paper lines found under a stamp (issue #6013).
class PaperLines {
  const PaperLines({required this.count, required this.bands});

  /// How many lines were the paper's: ruled lines, a grid, a margin line or
  /// a printed frame.
  final int count;

  /// The pixels along every line found, the paper's or not, which the ink's
  /// colour is not read from.
  final StampMask bands;
}

/// Finds the lines printed on the paper under a stamp in [mask] and, when
/// [remove] is set, takes them out of it.
///
/// A line is long, thin and straight, across or down the photo, tilted up
/// to 10 degrees and gently bowed as paper is. It is the paper's when it is
/// printed in another ink (a black rule under a blue stamp, a red margin, a
/// grey printed frame round a coloured stamp), or, in the ink's own tint,
/// when at least three run unbroken off two edges of the photo side by side,
/// as on ruled or squared paper. On such paper the pieces that cut a corner
/// of a tilted photo are lines too, however short. A single line or a frame
/// in the ink's tint, even a lighter or darker shade of it, is taken for the
/// stamp's own, and so is a frame cropped close or a row of small letters.
///
/// Where the stamp's ink lies on both sides of a line, the stamp crosses it
/// there and the line's pixels stay, so a line never cuts a stroke in two.
/// Thick bars are never lines: a line is at most 8 pixels or 1.2 % of the
/// photo's shorter side thick, whichever is more.
PaperLines findPaperLines(
  StampMask mask, {
  required StampChannels photo,
  required PaperColour paper,
  required Float32List norm,
  required bool remove,
}) {
  // A printed rule is a few pixels; the blur and the split between ink and
  // paper widen it by two or three more, whatever the photo's size.
  final maxThick = math.max(
    8,
    (math.min(mask.width, mask.height) * 0.012).round(),
  );
  final thin = StampMask.blank(mask.width, mask.height);
  final axes = [_Axis(mask, vertical: false), _Axis(mask, vertical: true)];
  final runs = [for (final axis in axes) _thinRuns(axis, maxThick, norm, thin)];
  final found = [
    for (var k = 0; k < axes.length; k++) _detect(axes[k], runs[k], maxThick),
  ];

  final bands = StampMask.blank(mask.width, mask.height);
  for (final line in found.expand((lines) => lines)) {
    line.markBand(bands);
  }
  final colours = _ColourReader(photo, paper);
  // The stamp's ink is what is neither a thin stroke, as every rule is, nor
  // on a line found. Either alone would let the paper's ink in: the spots
  // where its lines cross are no thin strokes, and on a page that is far from
  // flat pieces of its lines are not found. A stamp of thin strokes leaves next
  // to nothing of that, and one that is all lines nothing at all.
  final ink = colours.median(
    _sample(mask, norm, skip: [thin, bands], least: _minSample) ??
        _sample(mask, norm, skip: [bands], least: _minSample) ??
        _sample(mask, norm, skip: [thin]) ??
        _sample(mask, norm) ??
        const [],
  );
  final paperLines = <_Line>[];
  for (final (k, lines) in found.indexed) {
    for (final line in lines) {
      line.colour = colours.median(line.pixels);
      line.differs = _isOtherInk(line.colour, ink);
    }
    final isRuled = _isRuledPage([
      for (final line in lines)
        if (line.looksRuled && !line.differs) line,
    ], math.max(maxThick, _edge(axes[k].length) + 1));
    final ofPaper = [
      for (final line in lines)
        if (line.differs || (line.looksRuled && isRuled)) line,
    ];
    final corners = _cornerPieces(axes[k], runs[k], ofPaper);
    for (final line in corners) {
      line.markBand(bands);
    }
    paperLines
      ..addAll(ofPaper)
      ..addAll(corners);
  }

  if (remove && paperLines.isNotEmpty) {
    final cleared = StampMask.blank(mask.width, mask.height);
    for (final line in paperLines) {
      line.clear(cleared);
    }
    _dropStubs(mask, cleared);
  }
  return PaperLines(count: paperLines.length, bands: bands);
}

/// Colours whose tints ([_tint]) lie further apart than this are different
/// inks. A lighter or darker shade of one ink is the same ink.
const double _maxTintApart = 0.06;

/// A colour this close, in RGB levels, to the stamp's ink mixed with white is
/// that ink. A stroke only a few pixels wide is blurred into the paper on
/// both sides, which washes it out and so changes its tint.
const double _maxFromThinnedInk = 25;

/// Fewer pixels than this say little about the colour of the stamp's ink.
const int _minSample = 100;

/// Lines in the ink's colour count as ruled paper from this many.
const int _minRuled = 3;

/// Whether [lines], all along one axis and in the stamp's ink, are the rules
/// of a page: at least [_minRuled] places apart ([_placesRuled]), with most of
/// their ends at the photo's very edge.
///
/// The top and bottom of a box round the stamp and a divider in it are three
/// lines as well, and in a photo cropped close they end as near the edges as
/// a rule may ([_edgeShare]). None of them gets there, though, while a rule
/// that stops a little short, where the photo is soft or pale, is the
/// exception on its page.
bool _isRuledPage(List<_Line> lines, int apart) {
  final atEdge = lines.fold(0, (n, line) => n + line.endsAtEdge);
  return atEdge > lines.length && _placesRuled(lines, apart) >= _minRuled;
}

/// How many places on the page [lines], all along one axis, run through,
/// taking those less than [apart] pixels apart as one.
///
/// A stamp with a double border, cropped close, has two lines off the photo's
/// edges on each side. They are no two rules of a page. The ends of both lie
/// within [_edge] of the photo's edges, so the borders are no further apart
/// than that. Finely ruled paper has rules that close as well, but they go on
/// all the way down the page.
int _placesRuled(List<_Line> lines, int apart) {
  final offsets = [for (final line in lines) line.offset]..sort();
  var places = 0;
  var last = double.negativeInfinity;
  for (final offset in offsets) {
    if (offset - last < apart) continue;
    places++;
    last = offset;
  }
  return places;
}

/// How near the photo's edges, as a share of its length, a ruled line must
/// come. Real rules run off the photo, but one may fade out just before it.
const double _edgeShare = 0.01;

/// [_edgeShare] of an axis [length] pixels long, in pixels.
int _edge(int length) => math.max(2, (_edgeShare * length).round());

/// How much of its stretch over bare paper a ruled line must cover. The
/// bottoms of a row of letters line up as a line does, but with the gaps
/// between the letters in it.
const double _minUnbroken = 0.8;

/// The steepest tilt a line is looked for at.
final double _maxSlope = math.tan(10 * math.pi / 180);

/// A view of the mask with lines running along `u`: across for horizontal
/// lines, down for vertical ones.
class _Axis {
  _Axis(this.mask, {required this.vertical});

  final StampMask mask;
  final bool vertical;

  int get length => vertical ? mask.height : mask.width;
  int get across => vertical ? mask.width : mask.height;

  bool at(int u, int v) => vertical ? mask.at(v, u) : mask.at(u, v);

  int index(int u, int v) => vertical ? u * mask.width + v : v * mask.width + u;
}

/// An ink run [start] to [start] + [length] - 1 across one column of an axis:
/// thin ink on bare paper, or, with [inInk], a thin dark streak inside wider
/// ink, where a dark line runs under a lighter stamp.
class _Run {
  const _Run(this.start, this.length, {this.inInk = false});

  final int start;
  final int length;
  final bool inInk;

  double get centre => start + (length - 1) / 2;
}

/// How much darker, as a share of the paper's brightness, a streak must be
/// than the ink on both sides of it to be a line under the stamp.
const double _streakDepth = 0.15;

/// The runs of ink no thicker than [maxThick] across each column of [axis],
/// and the streaks that thin and dark inside wider ink, all marked in
/// [thin] as well.
List<List<_Run>> _thinRuns(
  _Axis axis,
  int maxThick,
  Float32List norm,
  StampMask thin,
) {
  final out = List<List<_Run>>.generate(axis.length, (_) => []);
  void mark(int u, int from, int to) {
    for (var t = from; t < to; t++) {
      final i = axis.index(u, t);
      thin.set(i % thin.width, i ~/ thin.width);
    }
  }

  final reach = maxThick ~/ 2 + 2;
  for (var u = 0; u < axis.length; u++) {
    var v = 0;
    while (v < axis.across) {
      if (!axis.at(u, v)) {
        v++;
        continue;
      }
      final start = v;
      while (v < axis.across && axis.at(u, v)) {
        v++;
      }
      if (v - start <= maxThick) {
        out[u].add(_Run(start, v - start));
        mark(u, start, v);
        continue;
      }
      // A wide run: look inside it for thin streaks darker than the ink
      // [reach] to either side.
      var t = start;
      while (t < v) {
        double at(int k) => norm[axis.index(u, k.clamp(start, v - 1))];
        bool streak(int k) {
          final here = at(k);
          return here < at(k - reach) - _streakDepth &&
              here < at(k + reach) - _streakDepth;
        }

        if (!streak(t)) {
          t++;
          continue;
        }
        final from = t;
        while (t < v && streak(t)) {
          t++;
        }
        if (t - from <= maxThick) {
          out[u].add(_Run(from, t - from, inInk: true));
          mark(u, from, t);
        }
      }
    }
  }
  return out;
}

/// The lines along [axis]: a Hough vote over the thin runs for the
/// strongest straight line, then that line followed run by run so a bow in
/// the paper is kept, until no line is supported by a fifth of the length.
List<_Line> _detect(_Axis axis, List<List<_Run>> runs, int maxThick) {
  final votes = _Votes(axis, runs);
  final minVotes = _minRuns(axis.length);
  final lines = <_Line>[];
  // The runs on no line yet, in order down each column.
  final free = [for (final column in runs) column.toList()];
  // Each pass takes at least one run out of the vote, so the search ends on
  // its own: a page of fine squares has a hundred rules or more each way.
  while (true) {
    final best = votes.strongest();
    if (best.votes < minVotes) break;

    final traced = _trace(axis, free, best.slope, best.offset, maxThick);
    // Nothing left to take the votes from: the next pass would find the same
    // line again.
    if (traced.near.isEmpty) break;
    // Whatever was on the line votes no more, line or not, so the search
    // moves on to the next one.
    for (final (u, run) in traced.near) {
      free[u].remove(run);
    }
    votes.take(traced.near);
    final line = traced.line;
    if (line != null) lines.add(line);
  }
  return lines;
}

/// The middle thickness of [runs], or 0 when there are none.
double _medianLength(Iterable<_Run> runs) {
  final lengths = [for (final run in runs) run.length]..sort();
  return lengths.isEmpty ? 0 : lengths[lengths.length ~/ 2].toDouble();
}

/// How many runs make a line along an axis [length] pixels long: a fifth.
int _minRuns(int length) => math.max(1, (0.2 * length).round());

/// The longest stretch of bare paper within one line along an axis [length]
/// pixels long.
int _maxGap(int length) => math.max(6, (0.04 * length).round());

/// How far from the centre of a line [thickness] pixels thick its own runs
/// can lie: half of it, and the pixel or two the photo's blur moves them.
double _lineReach(double thickness) => thickness / 2 + 2;

/// The line near `offset + slope * (u - middle)` along [axis], or null when
/// what is there is not one; and those of the [free] runs near it, which vote
/// no more.
({_Line? line, List<(int, _Run)> near}) _trace(
  _Axis axis,
  List<List<_Run>> free,
  double slope,
  double offset,
  int maxThick,
) {
  final length = axis.length;
  final (:centres, runs: matched) = _Follower(
    axis,
    free,
    maxThick,
  ).follow(slope, offset);

  // Only what lies on this line: the rules of fine squares can be closer
  // together than the thickest line looked for, and the next one still has to
  // be found.
  final reach = _lineReach(_medianLength(matched.nonNulls));
  final near = <(int, _Run)>[];
  final followed = <(int, _Run)>[];
  for (var u = 0; u < length; u++) {
    final column = free[u], v = centres[u];
    var k = _placeOf(column, v);
    while (k > 0 && v - column[k - 1].centre <= reach) {
      k--;
    }
    for (; k < column.length && column[k].centre - v <= reach; k++) {
      near.add((u, column[k]));
    }
    // The wide match only serves to follow a bow. A run beside the line is
    // not part of it: rows of dots or squares would add up to a rule.
    if (matched[u] case final run?) {
      followed.add((u, run));
      if ((run.centre - v).abs() > _onLine) matched[u] = null;
    }
  }
  if (near.isEmpty) return (line: null, near: followed);

  // The stretch the line covers: runs found, or ink hiding it where it
  // passes under the stamp, with no longer gap of bare paper.
  final maxGap = _maxGap(length);
  var bestFrom = -1, bestTo = -1, bestFound = 0;
  var from = -1, last = -1, foundHere = 0, gap = 0;
  void close() {
    if (from >= 0 && foundHere > bestFound) {
      bestFound = foundHere;
      bestFrom = from;
      bestTo = last;
    }
  }

  for (var u = 0; u < length; u++) {
    final v = centres[u].round();
    if (matched[u] != null) {
      if (from < 0) from = u;
      last = u;
      foundHere++;
      gap = 0;
    } else if (!axis.at(u, v)) {
      if (++gap > maxGap) {
        close();
        from = -1;
        foundHere = 0;
      }
    } else {
      gap = 0;
    }
  }
  close();
  if (bestFrom < 0) return (line: null, near: near);
  // Carry the stretch on over ink hiding the line at its ends, as where a
  // rule runs along a stamp's bar to the edge of the photo.
  bool hidden(int u) => matched[u] == null && axis.at(u, centres[u].round());
  while (bestFrom > 0 && hidden(bestFrom - 1)) {
    bestFrom--;
  }
  while (bestTo < length - 1 && hidden(bestTo + 1)) {
    bestTo++;
  }
  final span = bestTo - bestFrom + 1;
  if (bestFound < _minRuns(length) || bestFound < 0.3 * span) {
    return (line: null, near: near);
  }
  var gaps = 0;
  for (var u = bestFrom; u <= bestTo; u++) {
    if (matched[u] == null && !axis.at(u, centres[u].round())) gaps++;
  }
  final edge = _edge(length);
  // Whether the line runs off the photo at [u], one of its ends: through the
  // side, or, in a tilted photo, through the top or the bottom.
  bool leavesAt(int u) {
    final v = centres[u];
    return u <= edge ||
        u >= length - 1 - edge ||
        v <= _borderReach ||
        v >= axis.across - 1 - _borderReach;
  }

  // Whether it gets to the photo's very last pixel there.
  bool isAtEdge(int u) {
    if (u == 0 || u == length - 1) return true;
    final run = matched[u];
    return run != null &&
        (run.start == 0 || run.start + run.length == axis.across);
  }

  // The line's colour is read where it lies on bare paper; a streak under
  // the stamp is mixed with the ink.
  List<int> pixelsOf({required bool inInk}) => [
    for (var u = bestFrom; u <= bestTo; u++)
      if (matched[u] case final run? when run.inInk == inInk)
        for (var t = run.start; t < run.start + run.length; t++)
          axis.index(u, t),
  ];
  final bare = pixelsOf(inInk: false);
  return (
    line: _Line(
      axis: axis,
      from: bestFrom,
      to: bestTo,
      centres: Float64List.sublistView(centres, bestFrom, bestTo + 1),
      thickness: _medianLength(matched.getRange(bestFrom, bestTo + 1).nonNulls),
      looksRuled:
          leavesAt(bestFrom) &&
          leavesAt(bestTo) &&
          bestFound >= _minUnbroken * (bestFound + gaps),
      endsAtEdge: [bestFrom, bestTo].where(isAtEdge).length,
      pixels: bare.isNotEmpty ? bare : pixelsOf(inInk: true),
    ),
    near: near,
  );
}

/// One line found along an axis, from [from] to [to].
class _Line {
  _Line({
    required this.axis,
    required this.from,
    required this.to,
    required this.centres,
    required this.thickness,
    required this.looksRuled,
    required this.endsAtEdge,
    required this.pixels,
  });

  final _Axis axis;
  final int from;
  final int to;

  /// The line's centre across the axis at each position from [from].
  final Float64List centres;
  final double thickness;

  /// Whether the line runs off the photo at both ends and is unbroken where it
  /// lies on bare paper, as a line ruled on the page does.
  final bool looksRuled;

  /// How many of the line's two ends lie at the photo's very edge.
  final int endsAtEdge;

  /// Pixels of the line where it lies on bare paper, or, when it never
  /// does, where it runs under the stamp.
  final List<int> pixels;

  List<int> colour = const [0, 0, 0];

  /// Whether the line is printed in another ink than the stamp's.
  bool differs = false;

  /// How far the line moves across the axis for each pixel along it.
  double get slope =>
      from == to ? 0 : (centres.last - centres.first) / (to - from);

  /// Where the line, or its extension, passes the middle of the photo.
  double get offset => centres.first + slope * (axis.length / 2 - from);

  /// Whether the middle of [other] lies on this line.
  bool passes(_Line other) {
    final u = (other.from + other.to) ~/ 2;
    return u >= from &&
        u <= to &&
        (centres[u - from] - other.centres[u - other.from]).abs() <=
            _lineReach(thickness);
  }

  ({int lo, int hi}) _band(int u) {
    final c = centres[u - from], half = thickness / 2 + 1.5;
    return (lo: (c - half).floor(), hi: (c + half).ceil());
  }

  void markBand(StampMask bands) {
    for (var u = from; u <= to; u++) {
      final (:lo, :hi) = _band(u);
      for (var v = math.max(0, lo); v <= math.min(axis.across - 1, hi); v++) {
        final i = axis.index(u, v);
        bands.set(i % bands.width, i ~/ bands.width);
      }
    }
  }

  /// Clears the line from the mask and marks what it cleared in [cleared].
  ///
  /// In each column the ink is followed out of the line's band to either
  /// side. Where it runs on past the band on both sides, a stroke of the
  /// stamp crosses the line and all of it stays. Where it runs on to one
  /// side only, a stroke meets the line there: the half of the band on the
  /// paper side goes and the half against the stroke stays, so the stroke
  /// keeps its edge and is never cut. Elsewhere the line lies on bare paper
  /// and goes, with the pixel or two of soft edge around it.
  void clear(StampMask cleared) {
    final mask = axis.mask;
    void wipe(int u, int from, int to) {
      for (var v = math.max(0, from); v <= math.min(axis.across - 1, to); v++) {
        if (!axis.at(u, v)) continue;
        final i = axis.index(u, v);
        mask.clear(i % mask.width, i ~/ mask.width);
        cleared.set(i % mask.width, i ~/ mask.width);
      }
    }

    int reach(int u, int edge, int dir) {
      if (!axis.at(u, edge)) return 0;
      var n = 0;
      while (n < _strokeReach && axis.at(u, edge + dir * (n + 1))) {
        n++;
      }
      return n;
    }

    for (var u = from; u <= to; u++) {
      final (:lo, :hi) = _band(u);
      final before = reach(u, lo, -1), after = reach(u, hi, 1);
      final strokeBefore = before >= _strokeReach;
      final strokeAfter = after >= _strokeReach;
      final mid = centres[u - from].round();
      if (strokeBefore && strokeAfter) continue;
      if (strokeAfter) {
        wipe(u, lo - before, mid - 1);
      } else if (strokeBefore) {
        wipe(u, mid + 1, hi + after);
      } else {
        wipe(u, lo - before, hi + after);
      }
    }
  }
}

/// Ink running this many pixels on past a line's band is a stroke of the
/// stamp; less is the line's own soft edge.
const int _strokeReach = 2;

/// Reads a pixel's colour as it would look on evenly lit white paper.
class _ColourReader {
  const _ColourReader(this.photo, this.paper);

  final StampChannels photo;
  final PaperColour paper;

  List<int> at(int i) => [
    (photo.r[i] / paper.r[i]).round().clamp(0, 255),
    (photo.g[i] / paper.g[i]).round().clamp(0, 255),
    (photo.b[i] / paper.b[i]).round().clamp(0, 255),
  ];

  /// The per-channel median colour of up to 4000 of [pixels].
  List<int> median(List<int> pixels) {
    if (pixels.isEmpty) return const [0, 0, 0];
    final stride = math.max(1, pixels.length ~/ 4000);
    final r = <int>[], g = <int>[], b = <int>[];
    for (var k = 0; k < pixels.length; k += stride) {
      final c = at(pixels[k]);
      r.add(c[0]);
      g.add(c[1]);
      b.add(c[2]);
    }
    int mid(List<int> v) => (v..sort())[v.length ~/ 2];
    return [mid(r), mid(g), mid(b)];
  }
}

/// Which way a colour leans, brightness aside: each channel's share of the
/// sum, less a third, so grey, black and white all have none. Dark colours
/// lean less the darker they are, since their channels are mostly noise.
List<double> _tint(List<int> c) {
  final sum = c[0] + c[1] + c[2];
  if (sum == 0) return const [0, 0, 0];
  final weight = math.min(1.0, sum / 150);
  return [for (final v in c) (v / sum - 1 / 3) * weight];
}

double _tintApart(List<int> a, List<int> b) {
  final ta = _tint(a), tb = _tint(b);
  final dr = ta[0] - tb[0], dg = ta[1] - tb[1], db = ta[2] - tb[2];
  return math.sqrt(dr * dr + dg * dg + db * db);
}

/// Whether a line of colour [line] is printed in another ink than the stamp's
/// [ink]: its tint is another, and not because the stamp's own ink is thinned
/// by the paper around it.
bool _isOtherInk(List<int> line, List<int> ink) =>
    _tintApart(line, ink) > _maxTintApart &&
    _fromThinnedInk(line, ink) > _maxFromThinnedInk;

/// How far, in RGB levels, [colour] lies from the nearest mix of [ink] and
/// white.
double _fromThinnedInk(List<int> colour, List<int> ink) {
  var along = 0.0, whole = 0.0;
  for (var k = 0; k < 3; k++) {
    final toWhite = 255 - ink[k];
    along += (colour[k] - ink[k]) * toWhite;
    whole += toWhite * toWhite;
  }
  final share = whole == 0 ? 0.0 : (along / whole).clamp(0.0, 1.0);
  var sum = 0.0;
  for (var k = 0; k < 3; k++) {
    final off = colour[k] - (ink[k] + share * (255 - ink[k]));
    sum += off * off;
  }
  return math.sqrt(sum);
}

/// Up to about 20,000 of the ink pixels of [mask] in none of [skip], from the
/// stronger half of the ink, or null when there are fewer than [least].
List<int>? _sample(
  StampMask mask,
  Float32List norm, {
  List<StampMask> skip = const [],
  int least = 1,
}) {
  final w = mask.width;
  bool counts(int i) {
    final x = i % w, y = i ~/ w;
    return mask.at(x, y) && !skip.any((other) => other.at(x, y));
  }

  var total = 0;
  for (var i = 0; i < norm.length; i++) {
    if (counts(i)) total++;
  }
  if (total < least) return null;
  final stride = math.max(1, total ~/ 20000);
  final pixels = <int>[];
  var seen = 0;
  for (var i = 0; i < norm.length; i++) {
    if (counts(i) && seen++ % stride == 0) pixels.add(i);
  }
  final levels = [for (final i in pixels) norm[i]]..sort();
  final core = levels[levels.length ~/ 2];
  return [
    for (final i in pixels)
      if (norm[i] <= core) i,
  ];
}

/// Drops what is left of a line once it is cleared: ink areas touching
/// [cleared] that sit almost entirely beside it, too thin to be the stamp.
void _dropStubs(StampMask mask, StampMask cleared) {
  final w = mask.width, h = mask.height;
  final near = _dilate(cleared, 2);
  final seen = Uint8List(w * h);
  for (var start = 0; start < w * h; start++) {
    final sx = start % w, sy = start ~/ w;
    if (seen[start] != 0 || near[start] == 0 || !mask.at(sx, sy)) continue;
    final area = <int>[];
    var beside = 0;
    final queue = Queue<int>()..add(start);
    seen[start] = 1;
    while (queue.isNotEmpty) {
      final i = queue.removeFirst();
      area.add(i);
      if (near[i] != 0) beside++;
      final x = i % w, y = i ~/ w;
      for (final (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]) {
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
        final j = ny * w + nx;
        if (seen[j] != 0 || !mask.at(nx, ny)) continue;
        seen[j] = 1;
        queue.add(j);
      }
    }
    if (beside >= area.length * 0.9) {
      for (final i in area) {
        mask.clear(i % w, i ~/ w);
      }
    }
  }
}

/// [mask] grown by [radius] pixels in every direction, one byte per pixel.
Uint8List _dilate(StampMask mask, int radius) {
  final w = mask.width, h = mask.height;
  final across = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    var last = -radius - 1;
    for (var x = 0; x < w + radius; x++) {
      if (x < w && mask.at(x, y)) last = x;
      final target = x - radius;
      if (target >= 0 && target < w && x - last <= 2 * radius) {
        across[y * w + target] = 1;
      }
    }
  }
  final out = Uint8List(w * h);
  for (var x = 0; x < w; x++) {
    var last = -radius - 1;
    for (var y = 0; y < h + radius; y++) {
      if (y < h && across[y * w + x] != 0) last = y;
      final target = y - radius;
      if (target >= 0 && target < h && y - last <= 2 * radius) {
        out[target * w + x] = 1;
      }
    }
  }
  return out;
}
