part of 'stamp_paper_lines.dart';

/// The Hough vote of one axis: every thin run votes for each straight line it
/// could lie on, a slope and an offset, and the line with the most votes is
/// the strongest one on the page.
///
/// A page of small text or fine squares holds hundreds of lines and tens of
/// thousands of runs, and the search asks for the strongest line once for
/// each. So the offsets are split into blocks that remember their own best.
/// Votes are only ever taken back, so that best can only fall, and a block is
/// counted again only when it could still hold the strongest line.
class _Votes {
  _Votes._(this._length, this._slopes, this._margin, this._bins)
    : _blocks = (_bins + _blockSize - 1) ~/ _blockSize,
      _votes = Int32List(_slopes * _bins),
      _shift = Int32List(_slopes * _length * 2) {
    for (var row = 0, at = 0; row < _slopes; row++) {
      for (var u = 0; u < _length; u++) {
        final drift = _slope(row) * (u - _length / 2);
        _shift[at++] = (-drift).round() + _margin;
        _shift[at++] = (0.5 - drift).round() + _margin;
      }
    }
    // More than any line can have, so every block is counted before use.
    _blockTop = Int32List(_slopes * _blocks)
      ..fillRange(0, _slopes * _blocks, _uncounted);
    _blockBin = Int32List(_slopes * _blocks);
    _counted = Uint8List(_slopes * _blocks);
    _rowTop = Int32List(_slopes)..fillRange(0, _slopes, _uncounted);
    _rowBlock = Int32List(_slopes);
  }

  /// The votes of all [runs] along [axis].
  factory _Votes(_Axis axis, List<List<_Run>> runs) {
    // Slopes a few pixels of drift apart at the ends: the trace that follows
    // finds the line to within its tolerance either way.
    final slopes = (2 * _maxSlope / (_drift / axis.length)).ceil() + 1;
    final margin = (_maxSlope * axis.length / 2).ceil() + _drift;
    return _Votes._(axis.length, slopes, margin, axis.across + 2 * margin)
      .._tally([
        for (final (u, column) in runs.indexed)
          for (final run in column) (u, run),
      ], 1);
  }

  static const _drift = 3;
  static const _blockSize = 64;
  static const _uncounted = 0x7FFFFFFF;

  final int _length;
  final int _slopes;
  final int _margin;
  final int _bins;
  final int _blocks;

  /// The votes, a row of offsets for each slope.
  final Int32List _votes;

  /// How far each slope carries a run in each column on to its offset, for
  /// one centred on a pixel and one centred between two.
  final Int32List _shift;

  /// Each block's most votes, or more when it is not [_counted], and where.
  late final Int32List _blockTop, _blockBin;
  late final Uint8List _counted;

  /// Each row's highest [_blockTop], and the first block holding it.
  late final Int32List _rowTop, _rowBlock;

  double _slope(int row) => -_maxSlope + row * (_drift / _length);

  /// Takes the votes of [runs], each with its column, back.
  void take(List<(int, _Run)> runs) => _tally(runs, -1);

  void _tally(List<(int, _Run)> runs, int votes) {
    final columns = Int32List(runs.length), pixels = Int32List(runs.length);
    for (final (k, (u, run)) in runs.indexed) {
      final twice = 2 * run.start + run.length - 1;
      columns[k] = 2 * u + (twice & 1);
      pixels[k] = twice >> 1;
    }
    // A slope at a time, which keeps to one stretch of the table: the other
    // way round is several times slower.
    for (var row = 0; row < _slopes; row++) {
      final shifts = row * _length * 2;
      final bins = row * _bins, blocks = row * _blocks;
      for (var k = 0; k < pixels.length; k++) {
        final bin = pixels[k] + _shift[shifts + columns[k]];
        _votes[bins + bin] += votes;
        // A line's votes are those of three offsets side by side.
        _counted[blocks + (bin - 1) ~/ _blockSize] = 0;
        _counted[blocks + (bin + 1) ~/ _blockSize] = 0;
      }
    }
  }

  /// The line with the most votes: the first of them when several tie.
  ({int votes, double slope, double offset}) strongest() {
    while (true) {
      var row = 0;
      for (var other = 1; other < _slopes; other++) {
        if (_rowTop[other] > _rowTop[row]) row = other;
      }
      final block = _rowBlock[row], at = row * _blocks + block;
      if (_counted[at] != 0) {
        return (
          votes: _blockTop[at],
          slope: _slope(row),
          offset: (_blockBin[at] - _margin).toDouble(),
        );
      }
      _count(row, block);
    }
  }

  /// Counts [block] of [row] again, and finds the row's best block.
  void _count(int row, int block) {
    final votes = row * _bins, at = row * _blocks + block;
    final from = math.max(1, block * _blockSize);
    final to = math.min(_bins - 1, (block + 1) * _blockSize);
    var top = 0, topBin = from;
    for (var bin = from; bin < to; bin++) {
      final sum =
          _votes[votes + bin - 1] +
          _votes[votes + bin] +
          _votes[votes + bin + 1];
      if (sum > top) {
        top = sum;
        topBin = bin;
      }
    }
    _blockTop[at] = top;
    _blockBin[at] = topBin;
    _counted[at] = 1;

    final first = row * _blocks;
    var best = 0;
    for (var other = 1; other < _blocks; other++) {
      if (_blockTop[first + other] > _blockTop[first + best]) best = other;
    }
    _rowBlock[row] = best;
    _rowTop[row] = _blockTop[first + best];
  }
}

/// The place in [runs], which lie in order down their column, of the first
/// centred on [v] or beyond it.
int _placeOf(List<_Run> runs, double v) {
  var from = 0, to = runs.length;
  while (from < to) {
    final half = (from + to) >> 1;
    if (runs[half].centre < v) {
      from = half + 1;
    } else {
      to = half;
    }
  }
  return from;
}

/// The one of [runs] centred nearest to [v], at most [within] pixels away.
_Run? _nearest(List<_Run> runs, double v, double within) {
  final place = _placeOf(runs, v);
  final after = place < runs.length ? runs[place].centre - v : double.infinity;
  final before = place > 0 ? v - runs[place - 1].centre : double.infinity;
  if (after <= before) return after <= within ? runs[place] : null;
  return before <= within ? runs[place - 1] : null;
}
