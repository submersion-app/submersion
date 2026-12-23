part of 'stamp_paper_lines.dart';

/// How near, in pixels, a line's centre comes to the photo's border where the
/// line runs off it. The photo's blur moves the centre by a pixel or two.
const int _borderReach = 3;

/// How far a corner piece's slope may lie from the page's other rules, in
/// steps of [_slopeStep] either way: about a degree, for a page photographed
/// from an angle.
const int _slopeSteps = 3;
const double _slopeStep = 0.006;

/// The pieces of ruled lines that cut a corner of the photo along [axis].
///
/// On a tilted photo the outermost rules enter or leave through the top or
/// the bottom instead of the sides, down to a stub in the very corner, and
/// the short ones have too few votes for [_detect]. Once the page is known to
/// be ruled, by at least [_minRuled] of its [paperLines], their tilt says how
/// such a piece runs: it is one when it follows that tilt, leaves the photo at
/// both ends and is unbroken in between.
List<_Line> _cornerPieces(
  _Axis axis,
  List<List<_Run>> runs,
  List<_Line> paperLines,
  int maxThick,
) {
  final slopes = [
    for (final line in paperLines)
      if (line.looksRuled) line.slope,
  ]..sort();
  if (slopes.length < _minRuled) return const [];
  final tilt = slopes[slopes.length ~/ 2];

  final candidates = <_Line>[];
  for (var k = -_slopeSteps; k <= _slopeSteps; k++) {
    final slope = tilt + k * _slopeStep;
    // How far such a line drifts from one side of the photo to the other: the
    // deepest a piece can reach into a corner.
    final drift = (slope.abs() * axis.length).floor();
    for (var depth = -_borderReach; depth < drift; depth++) {
      for (final atEnd in [false, true]) {
        final line = _cornerPiece(axis, runs, slope, depth, atEnd: atEnd);
        if (line != null) candidates.add(line);
      }
    }
  }
  candidates.sort((a, b) => b.pixels.length.compareTo(a.pixels.length));

  final pieces = <_Line>[];
  for (final line in candidates) {
    bool isKnown(_Line other) => other.passes(line, maxThick);
    if (!paperLines.any(isKnown) && !pieces.any(isKnown)) pieces.add(line);
  }
  return pieces;
}

/// The corner piece that meets one side of the photo ([atEnd] or the start of
/// the axis) [depth] pixels from the border its [slope] carries it off
/// through, or null when there is none.
_Line? _cornerPiece(
  _Axis axis,
  List<List<_Run>> runs,
  double slope,
  int depth, {
  required bool atEnd,
}) {
  final steep = slope.abs();
  final overTop = atEnd == (slope > 0);
  final columns = math.min(
    axis.length,
    ((depth + _borderReach) / steep).ceil() + 1,
  );
  final matched = <int, _Run>{};
  var reached = -1, gaps = 0, gapsHere = 0;
  for (var i = 0; i < columns; i++) {
    final u = atEnd ? axis.length - 1 - i : i;
    final inward = math.max(0.0, depth - steep * i);
    final v = overTop ? inward : axis.across - 1 - inward;
    _Run? best;
    var bestGap = 2.5;
    for (final run in runs[u]) {
      final gap = (run.centre - v).abs();
      if (gap <= bestGap) {
        bestGap = gap;
        best = run;
      }
    }
    if (best != null) {
      matched[u] = best;
      reached = i;
      gaps += gapsHere;
      gapsHere = 0;
    } else if (!axis.at(u, v.round())) {
      // Bare paper: a gap if the piece goes on beyond it, its end if not.
      gapsHere++;
    }
  }
  if (matched.length < _borderReach) return null;
  if (matched.length < _minUnbroken * (matched.length + gaps)) return null;
  // It has to come from the side and get to the border.
  final sideGap = atEnd
      ? axis.length - 1 - matched.keys.first
      : matched.keys.first;
  if (sideGap > _borderReach || depth - steep * reached > _borderReach) {
    return null;
  }

  final far = atEnd ? axis.length - 1 - reached : reached;
  final from = atEnd ? far : 0, to = atEnd ? axis.length - 1 : far;
  double centre(int u) {
    final run = matched[u];
    if (run != null) return run.centre;
    final i = atEnd ? axis.length - 1 - u : u;
    final inward = math.max(0.0, depth - steep * i);
    return overTop ? inward : axis.across - 1 - inward;
  }

  final thicknesses = [for (final run in matched.values) run.length]..sort();
  return _Line(
    axis: axis,
    from: from,
    to: to,
    centres: Float64List.fromList([for (var u = from; u <= to; u++) centre(u)]),
    thickness: thicknesses[thicknesses.length ~/ 2].toDouble(),
    looksRuled: true,
    pixels: [
      for (final MapEntry(key: u, value: run) in matched.entries)
        for (var t = run.start; t < run.start + run.length; t++)
          axis.index(u, t),
    ],
  );
}
