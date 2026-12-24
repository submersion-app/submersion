part of 'stamp_paper_lines.dart';

/// How far, in pixels, a run's centre may lie from a line and be part of it.
const double _onLine = 2.5;

/// How often a line is followed at least, and at most. Each time it is carried
/// on by a sixteenth of the photo at both ends, so by the last it has come to
/// the edges from wherever it started.
const int _minPasses = 3;
const int _maxPasses = 16;

/// Bends a straight line along [axis] to the [free] runs near it, as a rule on
/// a page that is not quite flat is bent.
class _Follower {
  _Follower(this.axis, this.free, int maxThick)
    : _wide = maxThick / 2 + 2,
      _window = math.max(8, axis.length ~/ 16);

  final _Axis axis;

  /// The runs on no line yet, in order down each column.
  final List<List<_Run>> free;

  /// How far from the line, in pixels, its run in a column is looked for while
  /// it is still straight.
  final double _wide;

  /// The same once it has been bent to its runs. Where it crosses the stamp at
  /// a shallow angle, slices of the stamp's edge lie beside it, and a wide
  /// search would let them pull it away.
  static const double _narrow = 2 * _onLine;

  /// How many columns to either side the line's bend is averaged over, so one
  /// stray run does not move it: a sixteenth of the length.
  final int _window;

  /// The line `offset + slope * (u - middle)` bent to its runs: its centre in
  /// each column, and the run nearest to it there, or null where none is near.
  ({Float64List centres, List<_Run?> runs}) follow(
    double slope,
    double offset,
  ) {
    final length = axis.length;
    var centres = Float64List.fromList([
      for (var u = 0; u < length; u++) offset + slope * (u - length / 2),
    ]);
    var runs = <_Run?>[];
    var most = 0;
    for (var pass = 0; pass < _maxPasses; pass++) {
      final within = pass < _minPasses ? _wide : math.min(_wide, _narrow);
      final found = [
        for (var u = 0; u < length; u++) _nearest(free[u], centres[u], within),
      ];
      final bent = _bend(centres, found);
      final on = [
        for (final (u, run) in found.indexed)
          run != null && (run.centre - bent[u]).abs() <= _onLine ? run : null,
      ];
      final stretch = _longestStretch(bent, on);
      // Followed for as long as that makes it longer, and only when it is a
      // line already: a close search would make one out of a checkerboard.
      final longer = stretch.runs > most && most >= _minRuns(length);
      if (pass >= _minPasses && !longer) break;
      most = stretch.runs;
      _carryOn(bent, on, within, stretch.from, -1);
      _carryOn(bent, on, within, stretch.to, 1);
      centres = bent;
      runs = found;
    }
    return (centres: centres, runs: runs);
  }

  /// [centres] moved by how far the [found] runs lie from them on average.
  Float64List _bend(Float64List centres, List<_Run?> found) {
    final length = centres.length;
    final sums = Float64List(length + 1), counts = Int32List(length + 1);
    for (var u = 0; u < length; u++) {
      final run = found[u];
      sums[u + 1] = sums[u] + (run == null ? 0 : run.centre - centres[u]);
      counts[u + 1] = counts[u] + (run == null ? 0 : 1);
    }
    final bent = Float64List(length);
    for (var u = 0; u < length; u++) {
      final lo = math.max(0, u - _window);
      final hi = math.min(length, u + _window + 1);
      final n = counts[hi] - counts[lo];
      bent[u] = centres[u] + (n == 0 ? 0 : (sums[hi] - sums[lo]) / n);
    }
    return bent;
  }

  /// The stretch of the line with the most runs [on] it, with no gap of bare
  /// paper longer than [_maxGap]. Where the line crosses from one close rule to
  /// the next, one stretch ends and another begins.
  ({int from, int to, int runs}) _longestStretch(
    Float64List centres,
    List<_Run?> on,
  ) {
    var best = (from: 0, to: 0, runs: 0);
    final maxGap = _maxGap(on.length);
    var from = 0, runs = 0, bare = 0;
    for (var u = 0; u < on.length; u++) {
      if (on[u] == null) {
        if (!axis.at(u, centres[u].round())) bare++;
        continue;
      }
      if (runs == 0 || bare > maxGap) {
        from = u;
        runs = 0;
      }
      bare = 0;
      if (++runs > best.runs) best = (from: from, to: u, runs: runs);
    }
    return best;
  }

  /// Carries the line on past column [end], the last of its longest stretch in
  /// the direction [dir], the way it runs there, over [_window] columns of bare
  /// paper. Columns where ink hides it do not count, so it comes out on the
  /// other side of the stamp.
  ///
  /// A bowed rule soon leaves the straight line it was found on by more than a
  /// run is looked for, and what lies beyond would be missed: the rule would
  /// seem to end in the middle of the photo.
  void _carryOn(
    Float64List centres,
    List<_Run?> on,
    double within,
    int end,
    int dir,
  ) {
    // Where the last runs lead, from the middle of the outer half of them and
    // that of the inner half.
    final half = _window ~/ 2;
    final us = [0.0, 0.0], vs = [0.0, 0.0];
    var n = 0, bare = 0;
    for (var u = end; u >= 0 && u < on.length && n < 2 * half; u -= dir) {
      if (on[u] case final run?) {
        us[n ~/ half] += u / half;
        vs[n ~/ half] += run.centre / half;
        n++;
      } else if (!axis.at(u, centres[u].round())) {
        // A row of letters, broken as it is, says little about that.
        if (++bare > half) return;
      }
    }
    if (n < 2 * half) return;
    final slope = (vs[0] - vs[1]) / (us[0] - us[1]);

    final carried = <(int, double)>[];
    var met = 0, beforeMet = 0;
    bare = 0;
    for (var u = end + dir; u >= 0 && u < on.length; u += dir) {
      final v = vs[0] + slope * (u - us[0]);
      if (on[u] case final run?
          when identical(run, _nearest(free[u], v, within))) {
        // The line is on its run here already. Half a window of them is its
        // next stretch, beyond the stamp, which it follows better than this.
        if (met++ == 0) beforeMet = carried.length;
        if (met < half) continue;
        carried.length = beforeMet;
        break;
      }
      carried.add((u, v));
      if (!axis.at(u, v.round()) && ++bare >= _window) break;
    }
    for (final (u, v) in carried) {
      centres[u] = v;
    }
  }
}
