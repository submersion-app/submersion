import 'dart:math' as math;
import 'dart:typed_data';

/// One depth reading: seconds from the recording's own start, and metres.
typedef DepthReading = ({int seconds, double depth});

/// A recording's depth curve resampled to a fixed grid, so two of them can be
/// compared at any shift without interpolating again.
class DepthTrace {
  const DepthTrace._(this._depths, this._firstSlot, this.maxDepth);

  /// The trace of [readings], in any order, or null when they cannot decide
  /// whether two recordings are one dive: fewer than two usable readings, or
  /// less than [DiveProfileMatcher.minSubmergedSeconds] under water.
  static DepthTrace? of(Iterable<DepthReading> readings) {
    final sorted = [
      for (final r in readings)
        if (r.depth.isFinite) r,
    ]..sort((a, b) => a.seconds.compareTo(b.seconds));
    if (sorted.length < 2) return null;
    const grid = DiveProfileMatcher.gridSeconds;
    final firstSlot = (sorted.first.seconds / grid).ceil();
    final lastSlot = (sorted.last.seconds / grid).floor();
    final slots = lastSlot - firstSlot + 1;
    if (slots < 2 || slots > _maxSlots) return null;

    final depths = Float64List(slots);
    var next = 1;
    var submerged = 0;
    var maxDepth = 0.0;
    for (var i = 0; i < slots; i++) {
      final t = (firstSlot + i) * grid;
      while (next < sorted.length - 1 && sorted[next].seconds < t) {
        next++;
      }
      final a = sorted[next - 1];
      final b = sorted[next];
      final span = b.seconds - a.seconds;
      final depth = span <= 0
          ? b.depth
          : a.depth + (b.depth - a.depth) * (t - a.seconds) / span;
      depths[i] = depth;
      if (depth > DiveProfileMatcher.submergedMeters) submerged++;
      if (depth > maxDepth) maxDepth = depth;
    }
    if (submerged * grid < DiveProfileMatcher.minSubmergedSeconds) return null;
    return DepthTrace._(depths, firstSlot, maxDepth);
  }

  /// Two days of samples. A longer recording is a broken clock inside one
  /// file, not a dive.
  static const int _maxSlots = 2 * 24 * 3600 ~/ DiveProfileMatcher.gridSeconds;

  final Float64List _depths;

  /// The grid slot of the first depth, counted from the recording's start.
  final int _firstSlot;
  final double maxDepth;

  int get _length => _depths.length;
}

/// How well two recordings fit as one dive, at their best shift.
class ProfileFit {
  const ProfileFit({
    required this.offsetSeconds,
    required this.depthError,
    required this.recordedDepthError,
    required this.meanDepthDifference,
    required this.allowedError,
    required this.depthSpread,
  });

  /// Seconds to add to the second recording's times to land on the first's.
  final int offsetSeconds;

  /// Root mean square depth difference in metres, once a constant ratio
  /// between the two sensors (fresh against salt water) is taken out.
  final double depthError;

  /// The same error between the depths as recorded, the ratio left in.
  final double recordedDepthError;

  /// Mean depth difference in metres as the two computers show it.
  final double meanDepthDifference;

  /// The largest [depthError] two computers on one dive of this depth show.
  final double allowedError;

  /// Standard deviation of the depth over the part of the compared stretch
  /// spent under water: how much shape there is to recognise. Time at the
  /// surface is left out, or a few minutes of it would give a flat dive one.
  final double depthSpread;

  /// Whether the two are one dive recorded twice. The error has to be small
  /// for the depth, and small against the shape of the dive: on a flat pool
  /// dive any two dives lie close together, so closeness proves little.
  bool get isMatch =>
      depthError <= allowedError &&
      depthError <= DiveProfileMatcher.maxErrorShareOfSpread * depthSpread;

  /// Whether the two are one recording stored twice, not two computers.
  /// Judged on the depths as recorded: two sensors that differ by a constant
  /// ratio leave no error once it is taken out.
  bool get isSameRecording =>
      recordedDepthError < DiveProfileMatcher.sameRecordingMeters;

  /// 0.75 at the edge of [isMatch], 1 for a perfect fit, so a profile match
  /// always reads as probable and never as an exact hit it is not.
  double get score =>
      1 - 0.25 * (depthError / allowedError).clamp(0.0, 1.0).toDouble();

  /// Whether this fit is distinctly better than [other], so a choice between
  /// the two is no coin toss.
  bool isDistinctlyBetterThan(ProfileFit? other) =>
      other == null ||
      (other.depthError >= DiveProfileMatcher.distinctRatio * depthError &&
          other.depthError - depthError >= DiveProfileMatcher.distinctMeters);
}

/// Decides from the depth curves alone whether two recordings are one dive
/// (issue #6392), for a second computer whose clock cannot be trusted.
///
/// Much stricter than `ProfileAlignmentResult.isStrongMatch`, which places a
/// recording the diver already said belongs to the dive. Here the profile is
/// the only evidence, and that rule would accept 5 m of error on a 100 m
/// dive.
class DiveProfileMatcher {
  const DiveProfileMatcher();

  static const int gridSeconds = 10;

  /// How far apart the two recordings may have been started: a computer
  /// switched on at the shore against one that starts in the water. Wider
  /// than `ProfileAligner` searches, so a merge takes the shift found here
  /// instead of searching again.
  static const int maxShiftSeconds = 20 * 60;

  static const double submergedMeters = 1.5;

  /// Shorter recordings have too little shape to be recognised by.
  static const int minSubmergedSeconds = 10 * 60;

  /// What only one of the two recorded has to be time at the surface. A part
  /// deeper than this is a piece of the dive the other one lacks.
  static const double surfaceMeters = 3.0;
  static const int _edgeSlackSlots = 30 ~/ gridSeconds;

  static const double _minOverlap = 0.8;

  static const double _allowedErrorMeters = 0.4;
  static const double _allowedErrorPerMeter = 0.004;
  static const double maxErrorShareOfSpread = 0.25;

  /// Fresh against salt water is 3%.
  static const double _maxSensorRatio = 0.04;

  static const double distinctRatio = 1.5;
  static const double distinctMeters = 0.25;

  /// Two computers never agree this closely; one recording stored twice does.
  static const double sameRecordingMeters = 0.03;

  /// Maximum depths further apart than this cannot belong to one dive, so
  /// the profiles need not be read.
  static bool depthsCompatible(double a, double b) =>
      (a - b).abs() <= math.max(1.5, 0.08 * math.max(a, b));

  /// The best fit of [b] on [a], or null when no shift leaves only surface
  /// time unmatched. A fit is not yet a match: see [ProfileFit.isMatch].
  ProfileFit? fit(DepthTrace a, DepthTrace b) {
    final deepA = _deepRange(a);
    final deepB = _deepRange(b);
    final shorter = math.min(a._length, b._length);
    const reach = maxShiftSeconds ~/ gridSeconds;
    ProfileFit? best;
    for (var shift = -reach; shift <= reach; shift++) {
      // Slot i of [a] meets slot i - lag of [b].
      final lag = shift + b._firstSlot - a._firstSlot;
      final from = math.max(0, lag);
      final to = math.min(a._length, b._length + lag);
      if (to - from < _minOverlap * shorter) continue;
      if (!_covers(deepA, from, to) || !_covers(deepB, from - lag, to - lag)) {
        continue;
      }
      final candidate = _score(a, b, shift, lag, from, to);
      if (best == null || candidate.depthError < best.depthError) {
        best = candidate;
      }
    }
    return best;
  }

  /// The first and last slot deeper than [surfaceMeters].
  static (int, int)? _deepRange(DepthTrace trace) {
    int? first;
    var last = 0;
    for (var i = 0; i < trace._length; i++) {
      if (trace._depths[i] <= surfaceMeters) continue;
      first ??= i;
      last = i;
    }
    return first == null ? null : (first, last);
  }

  static bool _covers((int, int)? deep, int from, int to) =>
      deep == null ||
      (deep.$1 >= from - _edgeSlackSlots && deep.$2 < to + _edgeSlackSlots);

  static ProfileFit _score(
    DepthTrace a,
    DepthTrace b,
    int shift,
    int lag,
    int from,
    int to,
  ) {
    var sumAA = 0.0;
    var sumBB = 0.0;
    var sumAB = 0.0;
    var sumAbs = 0.0;
    var submerged = 0;
    var sumSubmerged = 0.0;
    var sumSubmergedSquared = 0.0;
    for (var i = from; i < to; i++) {
      final x = a._depths[i];
      final y = b._depths[i - lag];
      sumAA += x * x;
      sumBB += y * y;
      sumAB += x * y;
      sumAbs += (x - y).abs();
      if (x > submergedMeters) {
        submerged++;
        sumSubmerged += x;
        sumSubmergedSquared += x * x;
      }
    }
    final n = to - from;
    final ratio = sumBB <= 0
        ? 1.0
        : (sumAB / sumBB).clamp(1 - _maxSensorRatio, 1 + _maxSensorRatio);
    double errorAt(double ratio) => math.sqrt(
      math.max(0, (sumAA - 2 * ratio * sumAB + ratio * ratio * sumBB) / n),
    );
    final mean = submerged == 0 ? 0.0 : sumSubmerged / submerged;
    return ProfileFit(
      offsetSeconds: shift * gridSeconds,
      depthError: errorAt(ratio),
      recordedDepthError: errorAt(1),
      meanDepthDifference: sumAbs / n,
      allowedError:
          _allowedErrorMeters +
          _allowedErrorPerMeter * math.max(a.maxDepth, b.maxDepth),
      depthSpread: submerged == 0
          ? 0
          : math.sqrt(
              math.max(0, sumSubmergedSquared / submerged - mean * mean),
            ),
    );
  }

  /// The one of [fits] that matches and stands out from every other, or null
  /// when none matches or the choice would be a guess.
  MapEntry<K, ProfileFit>? pick<K>(Map<K, ProfileFit> fits) {
    final ranked = fits.entries.toList()
      ..sort((a, b) => a.value.depthError.compareTo(b.value.depthError));
    final best = ranked.firstOrNull;
    if (best == null || !best.value.isMatch) return null;
    final second = ranked.length > 1 ? ranked[1].value : null;
    return best.value.isDistinctlyBetterThan(second) ? best : null;
  }
}
