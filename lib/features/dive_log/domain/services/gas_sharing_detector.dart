import 'dart:math' as math;

/// One reading of a series on a dive's own timeline: seconds from the start
/// of the dive, and a depth in metres or a cylinder pressure in bar.
typedef GasSharingSample = ({int t, double value});

/// What the detector reads of one diver's dive: the depth profile and the
/// pressure series of the one cylinder the diver breathed.
class GasSharingSeries {
  const GasSharingSeries({required this.depths, required this.pressures});

  /// Depth in metres, ordered by time.
  final List<GasSharingSample> depths;

  /// Cylinder pressure in bar, ordered by time.
  final List<GasSharingSample> pressures;
}

/// A stretch of a dive in which two divers breathed from one cylinder.
class GasSharingPeriod {
  const GasSharingPeriod({
    required this.startTimestamp,
    required this.endTimestamp,
    required this.rateRatio,
  });

  /// Seconds from the start of the diver's own dive.
  final int startTimestamp;
  final int endTimestamp;

  /// The diver's depth-corrected consumption in the period over their usual
  /// consumption on this dive: about 2 for the donor, about 0 for the diver
  /// on the buddy's gas.
  final double rateRatio;

  /// Whether the diver's own cylinder supplied both divers.
  bool get isDonor => rateRatio >= GasSharingDetector.roleSplitRatio;
}

/// Finds the periods in which two divers of one dive shared a cylinder
/// (issue #5709).
///
/// The sign is in the two pressure series together: one cylinder stops
/// dropping while the other drops at well above that diver's usual rate, and
/// the two divers are at the same depth. One series alone cannot tell a
/// donation from hard work, so a dive with no buddy data has no finding.
///
/// Pure: no IO, and the same series always give the same periods, so two
/// devices reviewing one dive agree.
class GasSharingDetector {
  const GasSharingDetector();

  /// Width of the window a consumption rate is fitted over. A transmitter
  /// reports whole bar every few seconds, so a shorter window reads steps,
  /// not a rate.
  static const int rateWindowSeconds = 90;

  /// The least a fitted window must span, and the longest gap it may hold.
  /// A dropout reads as a flat cylinder, so a window with one is not judged.
  static const int minWindowSpanSeconds = 60;
  static const int maxSampleGapSeconds = 30;

  /// Samples shallower than this are not judged: at the surface a diver may
  /// breathe from a snorkel, and the cylinder is flat for that reason.
  static const double minDepthMeters = 3.0;

  /// The receiver's cylinder drops at no more than this share of their usual
  /// rate, and the donor's at no less than this multiple of theirs.
  static const double flatRatio = 0.25;
  static const double donorRatio = 1.5;

  /// Below this ratio the diver was on the buddy's gas, above it the donor.
  static const double roleSplitRatio = 0.75;

  /// Two divers sharing a cylinder are within a hose length of each other.
  static const double maxDepthDifferenceMeters = 3.0;

  /// The shortest period reported, measured between its estimated edges
  /// ([_edgeSeconds]), and the longest break that does not split one period
  /// in two.
  static const int minPeriodSeconds = 120;
  static const int maxGapSeconds = 45;

  /// The least time a usual rate is taken from.
  static const int minBaselineSeconds = 300;

  /// A cylinder that gains more than this in a period was refilled or its
  /// sensor is at fault. A cylinder that is not breathed warms by a bar or
  /// two, which is under it.
  static const double maxPressureRiseBar = 5.0;

  /// How far either side of a start together and of the clocks' offset the
  /// search for the shift between two profiles reaches, and the step it
  /// takes.
  static const int maxClockOffsetSeconds = 120;
  static const int _offsetStepSeconds = 10;
  static const int _stepSeconds = 10;

  /// The periods of [own]'s dive in which the diver shared a cylinder with
  /// any of [buddies], in time order. [buddies] come nearest start first; a
  /// period that overlaps one already found with a nearer buddy is the same
  /// share seen twice, and is left out.
  List<GasSharingPeriod> detectAll({
    required GasSharingSeries own,
    required List<({GasSharingSeries series, int startOffsetSeconds})> buddies,
  }) {
    final found = <GasSharingPeriod>[];
    for (final buddy in buddies) {
      for (final period in detect(
        own: own,
        buddy: buddy.series,
        buddyStartOffsetSeconds: buddy.startOffsetSeconds,
      )) {
        final overlaps = found.any(
          (p) =>
              period.startTimestamp <= p.endTimestamp &&
              p.startTimestamp <= period.endTimestamp,
        );
        if (!overlaps) found.add(period);
      }
    }
    return [...found]
      ..sort((a, b) => a.startTimestamp.compareTo(b.startTimestamp));
  }

  /// The periods of [own]'s dive in which [own] and [buddy] shared a
  /// cylinder. [buddyStartOffsetSeconds] is how long after [own]'s dive the
  /// buddy's started, by the two computers' clocks.
  List<GasSharingPeriod> detect({
    required GasSharingSeries own,
    required GasSharingSeries buddy,
    required int buddyStartOffsetSeconds,
  }) {
    if (own.depths.length < 2 ||
        buddy.depths.length < 2 ||
        own.pressures.length < 2 ||
        buddy.pressures.length < 2) {
      return const [];
    }
    final offset = _alignedOffset(own, buddy, buddyStartOffsetSeconds);
    final buddyDepths = _shifted(buddy.depths, offset);
    final buddyPressures = _shifted(buddy.pressures, offset);

    final start = math.max(own.depths.first.t, buddyDepths.first.t);
    final end = math.min(own.depths.last.t, buddyDepths.last.t);
    if (end - start < minBaselineSeconds) return const [];

    final times = [for (var t = start; t <= end; t += _stepSeconds) t];
    final ownRates = _rates(times, own.depths, own.pressures);
    final buddyRates = _rates(times, buddyDepths, buddyPressures);
    final ownBase = _baseline(ownRates);
    final buddyBase = _baseline(buddyRates);
    if (ownBase == null || buddyBase == null) return const [];

    // +1 where the diver's own cylinder supplies both, -1 where the diver is
    // on the buddy's gas, 0 elsewhere.
    final roles = List<int>.filled(times.length, 0);
    for (var i = 0; i < times.length; i++) {
      final mine = ownRates[i];
      final theirs = buddyRates[i];
      if (mine == null || theirs == null) continue;
      final ownDepth = _interpolate(own.depths, times[i]);
      final buddyDepth = _interpolate(buddyDepths, times[i]);
      if (ownDepth == null || buddyDepth == null) continue;
      if ((ownDepth - buddyDepth).abs() > maxDepthDifferenceMeters) continue;
      final ownRatio = mine / ownBase;
      final buddyRatio = theirs / buddyBase;
      if (ownRatio >= donorRatio && buddyRatio <= flatRatio) {
        roles[i] = 1;
      } else if (ownRatio <= flatRatio && buddyRatio >= donorRatio) {
        roles[i] = -1;
      }
    }

    // Where between the grid centres [inner], which judged a share of
    // [role], and [outer], which did not, the centre stopped judging it: the
    // ratio tests change about linearly between neighbouring centres, so
    // the first of them to fail going outward is interpolated. The grid
    // centre itself where [outer] has no rates, or failed on depth alone.
    double crossing(int inner, int outer, int role) {
      final at = times[inner].toDouble();
      if (outer < 0 || outer >= times.length) return at;
      final ownOut = ownRates[outer];
      final buddyOut = buddyRates[outer];
      if (ownOut == null || buddyOut == null) return at;
      final ownIn = ownRates[inner]! / ownBase;
      final buddyIn = buddyRates[inner]! / buddyBase;
      final donorIn = role == 1 ? ownIn : buddyIn;
      final receiverIn = role == 1 ? buddyIn : ownIn;
      final donorOut = role == 1 ? ownOut / ownBase : buddyOut / buddyBase;
      final receiverOut = role == 1 ? buddyOut / buddyBase : ownOut / ownBase;
      var fraction = 1.0;
      if (donorOut < donorRatio && donorIn > donorOut) {
        fraction = math.min(
          fraction,
          (donorIn - donorRatio) / (donorIn - donorOut),
        );
      }
      if (receiverOut > flatRatio && receiverOut > receiverIn) {
        fraction = math.min(
          fraction,
          (flatRatio - receiverIn) / (receiverOut - receiverIn),
        );
      }
      if (fraction >= 1.0) return at;
      return at + (times[outer] - times[inner]) * math.max(0.0, fraction);
    }

    final periods = <GasSharingPeriod>[];
    for (final run in _runs(times, roles)) {
      // The donor's highest and the receiver's lowest ratio among the
      // windows that judged the share: their rates inside it.
      var donorIn = double.negativeInfinity;
      var receiverIn = double.infinity;
      for (var i = 0; i < times.length; i++) {
        if (times[i] < run.start || times[i] > run.end) continue;
        if (roles[i] != run.role) continue;
        final ownRatio = ownRates[i]! / ownBase;
        final buddyRatio = buddyRates[i]! / buddyBase;
        donorIn = math.max(donorIn, run.role == 1 ? ownRatio : buddyRatio);
        receiverIn = math.min(
          receiverIn,
          run.role == 1 ? buddyRatio : ownRatio,
        );
      }
      final edge = _edgeSeconds(donorIn: donorIn, receiverIn: receiverIn);
      // The share's edges: where the window centre started and stopped
      // judging it, found between grid centres so the estimate does not
      // depend on where the 10 s grid falls, then the edge allowance. Kept
      // inside the judged timeline and clear of the period before, and
      // rounded outward so rounding alone never drops a two-minute share.
      final first = (run.start - times.first) ~/ _stepSeconds;
      final last = (run.end - times.first) ~/ _stepSeconds;
      final startT = math.max(
        math.max(
          times.first,
          (crossing(first, first - 1, run.role) - edge).floor(),
        ),
        periods.isEmpty ? times.first : periods.last.endTimestamp + 1,
      );
      final endT = math.min(
        times.last,
        (crossing(last, last + 1, run.role) + edge).ceil(),
      );
      if (endT - startT < minPeriodSeconds) continue;
      final flat = run.role == 1 ? buddyPressures : own.pressures;
      if (_rise(flat, startT, endT) > maxPressureRiseBar) continue;
      // The rate ratio from the windows that judged the share, which lie
      // mostly inside it, not from the edge windows that straddle it.
      final ratios = [
        for (var i = 0; i < times.length; i++)
          if (times[i] >= run.start &&
              times[i] <= run.end &&
              ownRates[i] != null)
            ownRates[i]! / ownBase,
      ];
      if (ratios.isEmpty) continue;
      final mean = ratios.reduce((a, b) => a + b) / ratios.length;
      periods.add(
        GasSharingPeriod(
          startTimestamp: startT,
          endTimestamp: endT,
          // Two decimals: the stored value is part of a finding's identity
          // across devices, and floating-point noise must not split it.
          rateRatio: math.max(0, (mean * 100).round() / 100),
        ),
      );
    }
    return periods;
  }

  /// How far a share's edges lie outside the first and last window centres
  /// that judged it. A centre judges the share only once enough of its
  /// window lies inside: the receiver's cylinder reads as flat once its
  /// ratio is at most [flatRatio], and the donor's as fast once its ratio
  /// is at least [donorRatio]. [receiverIn] and [donorIn] are their ratios
  /// inside the share. Whichever test needs more of the window inside sets
  /// the edge: about 15.6 s of a 90 s window for a donor at twice its usual
  /// rate and a receiver at none, more for a lighter share. Without it a
  /// two-minute share measures under 90 s and is lost.
  double _edgeSeconds({required double donorIn, required double receiverIn}) {
    // A least-squares slope weighs a window's middle over its ends: its
    // weight falls off as T^2/4 - t^2 across a window of width T. So "the
    // share inside" is a share of that weight, not of the width. A window
    // with weight w inside reads (1 - w) + w * ratio-inside, so the receiver
    // passes once w >= (1 - flatRatio) / (1 - receiverIn), and the donor
    // once w >= (donorRatio - 1) / (donorIn - 1).
    final q = math.min(math.max(receiverIn, 0.0), flatRatio);
    final receiverInside = (1 - flatRatio) / (1 - q);
    final donorInside = donorIn > 1 ? (donorRatio - 1) / (donorIn - 1) : 1.0;
    final inside = math.min(
      1.0,
      math.max(0.5, math.max(receiverInside, donorInside)),
    );
    // The weight outside a stretch x of the width at one end is
    // 3x^2 - 2x^3; solve it for the stretch the window may leave outside.
    final outside = 1 - inside;
    var lo = 0.0;
    var hi = 0.5;
    for (var k = 0; k < 40; k++) {
      final mid = (lo + hi) / 2;
      if (3 * mid * mid - 2 * mid * mid * mid < outside) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return (0.5 - lo) * rateWindowSeconds;
  }

  /// [startOffset] corrected to the shift at which the two depth profiles
  /// agree best. Each series is timed from its own start, so two divers who
  /// entered together are at a shift near 0 whatever their clocks say, and
  /// a buddy who entered later is near the clocks' offset: dive computer
  /// clocks are often minutes apart. The search covers both, each
  /// [maxClockOffsetSeconds] either side, and a tie keeps the shift nearest
  /// the clocks' own.
  int _alignedOffset(
    GasSharingSeries own,
    GasSharingSeries buddy,
    int startOffset,
  ) {
    final probes = _probes(own.depths);
    // Whole steps either side of startOffset, so it is itself a candidate.
    final below = _ceilSteps(maxClockOffsetSeconds + math.max(0, startOffset));
    final above = _ceilSteps(maxClockOffsetSeconds + math.max(0, -startOffset));
    var best = startOffset;
    var bestError = double.infinity;
    for (var delta = -below; delta <= above; delta += _offsetStepSeconds) {
      final candidate = startOffset + delta;
      var sum = 0.0;
      var count = 0;
      for (final sample in probes) {
        final other = _interpolate(buddy.depths, sample.t - candidate);
        if (other == null) continue;
        sum += (sample.value - other).abs();
        count++;
      }
      if (count == 0 || count < probes.length ~/ 2) continue;
      final error = sum / count;
      // A tie keeps the offset nearest the clocks' own.
      if (error < bestError - 1e-9 ||
          ((error - bestError).abs() <= 1e-9 &&
              delta.abs() < (best - startOffset).abs())) {
        bestError = error;
        best = candidate;
      }
    }
    return best;
  }

  /// [seconds] rounded up to whole offset steps.
  int _ceilSteps(int seconds) =>
      (seconds + _offsetStepSeconds - 1) ~/
      _offsetStepSeconds *
      _offsetStepSeconds;

  /// [depths] thinned to one sample per [_stepSeconds], so the offset search
  /// costs the same on a profile sampled every second as on a sparse one.
  List<GasSharingSample> _probes(List<GasSharingSample> depths) {
    final probes = <GasSharingSample>[];
    for (final s in depths) {
      if (probes.isEmpty || s.t - probes.last.t >= _stepSeconds) probes.add(s);
    }
    return probes;
  }

  List<GasSharingSample> _shifted(List<GasSharingSample> series, int by) => [
    for (final s in series) (t: s.t + by, value: s.value),
  ];

  /// The consumption rate at each of [times] in bar per second at the
  /// surface: the fitted pressure drop over the window, divided by the
  /// ambient pressure at the window's mean depth. Null where the window
  /// cannot be judged.
  List<double?> _rates(
    List<int> times,
    List<GasSharingSample> depths,
    List<GasSharingSample> pressures,
  ) {
    const half = rateWindowSeconds ~/ 2;
    final rates = List<double?>.filled(times.length, null);
    var from = 0;
    // The first depth sample of the window. Like [from] it only moves
    // forward, so each step reads its own window and not the whole profile:
    // a six-hour dive at one sample a second has tens of thousands of them.
    var depthFrom = 0;
    for (var i = 0; i < times.length; i++) {
      final lo = times[i] - half;
      final hi = times[i] + half;
      while (from < pressures.length && pressures[from].t < lo) {
        from++;
      }
      while (depthFrom < depths.length && depths[depthFrom].t < lo) {
        depthFrom++;
      }
      var to = from;
      while (to < pressures.length && pressures[to].t <= hi) {
        to++;
      }
      if (to - from < 3) continue;
      final window = pressures.sublist(from, to);
      if (window.last.t - window.first.t < minWindowSpanSeconds) continue;
      var gapped = false;
      for (var k = 1; k < window.length; k++) {
        if (window[k].t - window[k - 1].t > maxSampleGapSeconds) gapped = true;
      }
      if (gapped) continue;
      final depth = _meanDepth(depths, depthFrom, hi);
      if (depth == null || depth < minDepthMeters) continue;
      rates[i] = -_slope(window) / (1 + depth / 10);
    }
    return rates;
  }

  /// Least-squares slope of [window] in bar per second.
  double _slope(List<GasSharingSample> window) {
    final n = window.length;
    final meanT = window.fold<double>(0, (a, s) => a + s.t) / n;
    final meanP = window.fold<double>(0, (a, s) => a + s.value) / n;
    var num = 0.0;
    var den = 0.0;
    for (final s in window) {
      num += (s.t - meanT) * (s.value - meanP);
      den += (s.t - meanT) * (s.t - meanT);
    }
    return den == 0 ? 0 : num / den;
  }

  /// The mean of [depths] from index [from], the window's first sample, up
  /// to and including time [hi].
  double? _meanDepth(List<GasSharingSample> depths, int from, int hi) {
    var sum = 0.0;
    var count = 0;
    for (var k = from; k < depths.length && depths[k].t <= hi; k++) {
      sum += depths[k].value;
      count++;
    }
    return count == 0 ? null : sum / count;
  }

  /// The diver's usual rate: the median of the judged windows. A shared
  /// period is the smaller part of a dive, so it does not move the median.
  double? _baseline(List<double?> rates) {
    final judged = [for (final r in rates) ?r]..sort();
    if (judged.length * _stepSeconds < minBaselineSeconds) return null;
    final median = judged[judged.length ~/ 2];
    return median > 0 ? median : null;
  }

  double? _interpolate(List<GasSharingSample> series, int t) {
    if (series.isEmpty || t < series.first.t || t > series.last.t) return null;
    var lo = 0;
    var hi = series.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) ~/ 2;
      if (series[mid].t <= t) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final a = series[lo];
    final b = series[hi];
    if (b.t == a.t) return a.value;
    return a.value + (b.value - a.value) * (t - a.t) / (b.t - a.t);
  }

  /// Stretches of one role, with breaks of up to [maxGapSeconds] closed.
  List<({int start, int end, int role})> _runs(
    List<int> times,
    List<int> roles,
  ) {
    final runs = <({int start, int end, int role})>[];
    for (var i = 0; i < times.length; i++) {
      final role = roles[i];
      if (role == 0) continue;
      if (runs.isNotEmpty &&
          runs.last.role == role &&
          times[i] - runs.last.end <= maxGapSeconds) {
        runs[runs.length - 1] = (
          start: runs.last.start,
          end: times[i],
          role: role,
        );
      } else {
        runs.add((start: times[i], end: times[i], role: role));
      }
    }
    return runs;
  }

  /// The most [series] gains between a reading in the period and a later one.
  double _rise(List<GasSharingSample> series, int start, int end) {
    var lowest = double.infinity;
    var rise = 0.0;
    for (final s in series) {
      if (s.t < start) continue;
      if (s.t > end) break;
      lowest = math.min(lowest, s.value);
      rise = math.max(rise, s.value - lowest);
    }
    return rise;
  }
}
