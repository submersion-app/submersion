/// The part of a recording the diver spent underwater, which is what a
/// whole-dive SAC or RMV divides by (issue #2930).
///
/// Some computers keep logging while a transmitter is pressurised, so a
/// recording can end with minutes at the surface, and some start before the
/// descent. Counting those minutes as breathing time at depth makes the rate
/// read too low. Pure: the dive entity runs it on its profile and the derived
/// metrics repository on the same merged profile, so both report the same
/// window.
library;

import 'dart:math' as math;

import 'package:submersion/core/utils/time_weighted_mean.dart';
import 'package:submersion/features/dive_log/domain/services/surface_breathing.dart';

export 'package:submersion/features/dive_log/domain/services/surface_breathing.dart'
    show SurfaceBreathing;

/// A sample deeper than this, in metres, is underwater; one at or above it
/// is at the surface. Matches the buoyancy twin analyzer's surface depth.
const double kGasUseSurfaceDepthM = 1.0;

/// How long a dive's gas was breathed, and the mean depth over that time:
/// what a whole-dive SAC or RMV divides by in place of the runtime and the
/// recorded average depth.
class GasUse {
  final int seconds;

  /// Metres, time-weighted over [seconds].
  final double avgDepth;

  const GasUse({required this.seconds, required this.avgDepth});

  @override
  bool operator ==(Object other) =>
      other is GasUse && other.seconds == seconds && other.avgDepth == avgDepth;

  @override
  int get hashCode => Object.hash(seconds, avgDepth);

  @override
  String toString() => 'GasUse($seconds s, $avgDepth m)';
}

/// A stretch of a recording, in its own seconds.
typedef GasUseInterval = ({int start, int end});

/// The [GasUse] of one recording, with where in it the window sits, in the
/// recording's own seconds.
class GasUseWindow {
  final int startSeconds;
  final int endSeconds;

  /// Surface intervals inside the window that are left out of it, in time
  /// order (issue #5308): the diver came up in the middle of the dive.
  final List<GasUseInterval> gaps;

  /// Metres, time-weighted over [intervals].
  final double avgDepth;

  const GasUseWindow({
    required this.startSeconds,
    required this.endSeconds,
    required this.avgDepth,
    this.gaps = const [],
  });

  /// The underwater time: the window less its [gaps].
  int get seconds =>
      endSeconds -
      startSeconds -
      gaps.fold(0, (total, g) => total + g.end - g.start);

  /// When, in the recording's seconds, the diver had been underwater for
  /// [seconds] since [startSeconds]: a runtime is a length of underwater
  /// time, so a cap at it skips the [gaps] (issue #5308). [endSeconds] when
  /// the window is shorter.
  int endAfterUnderwater(int seconds) {
    var left = seconds;
    for (final i in intervals) {
      final length = i.end - i.start;
      if (left <= length) return i.start + left;
      left -= length;
    }
    return endSeconds;
  }

  /// The stretches of the window the diver was underwater, in time order:
  /// from [startSeconds] to [endSeconds] with the [gaps] cut out.
  List<GasUseInterval> get intervals {
    final result = <GasUseInterval>[];
    var from = startSeconds;
    for (final gap in gaps) {
      if (gap.start > from) result.add((start: from, end: gap.start));
      from = gap.end;
    }
    if (endSeconds > from) result.add((start: from, end: endSeconds));
    return result;
  }

  GasUse get use => GasUse(seconds: seconds, avgDepth: avgDepth);
}

/// The window of [samples] from the end of the leading surface run to the
/// start of the trailing one, less the surface intervals in between.
///
/// The window opens at the sample just before the first one deeper than
/// [kGasUseSurfaceDepthM], where the descent starts, and closes at the sample
/// just after the last one, where the ascent ends. A surface interval in the
/// middle of the dive, two or more samples in a row at the surface, is left
/// out the same way, from the sample where the ascent ends to the one where
/// the next descent starts (issue #5308). Any gas breathed there still counts
/// in what the cylinders lost; only the minutes do not. Null with fewer than
/// two samples or with none underwater. A recording with no surface time
/// still has a window, the whole of it, so every rate of a dive with a
/// profile reads its time and depth from the samples, never from the
/// computer's summary on one dive and the samples on the next (issue #5308).
///
/// [surfaceBreathing] stretches the window back over surface time a cylinder
/// was breathed in (see `surfaceBreathingOf`): to the sample at or before its
/// `from`, and to the sample at or after its `until`. It never shrinks it.
GasUseWindow? gasUseWindowOf<T>(
  Iterable<T> samples, {
  required int Function(T sample) time,
  required double Function(T sample) depth,
  SurfaceBreathing? surfaceBreathing,
}) {
  final ordered = [for (final s in samples) (t: time(s), d: depth(s))]
    ..sort((a, b) => a.t.compareTo(b.t));
  if (ordered.length < 2) return null;

  final first = ordered.indexWhere((s) => s.d > kGasUseSurfaceDepthM);
  if (first < 0) return null;
  final last = ordered.lastIndexWhere((s) => s.d > kGasUseSurfaceDepthM);

  var startIndex = first > 0 ? first - 1 : first;
  var endIndex = last < ordered.length - 1 ? last + 1 : last;
  final from = surfaceBreathing?.from;
  if (from != null) {
    final at = ordered.lastIndexWhere((s) => s.t <= from);
    startIndex = math.min(startIndex, math.max(at, 0));
  }
  final until = surfaceBreathing?.until;
  if (until != null) {
    final at = ordered.indexWhere((s) => s.t >= until);
    endIndex = math.max(endIndex, at < 0 ? ordered.length - 1 : at);
  }

  // Runs of surface samples between two underwater ones, inside the window.
  final gaps = <GasUseInterval>[];
  var i = first + 1;
  while (i < last) {
    if (ordered[i].d > kGasUseSurfaceDepthM) {
      i++;
      continue;
    }
    var j = i;
    while (j + 1 < last && ordered[j + 1].d <= kGasUseSurfaceDepthM) {
      j++;
    }
    final gap = (start: ordered[i].t, end: ordered[j].t);
    if (gap.end > gap.start &&
        gap.start >= ordered[startIndex].t &&
        gap.end <= ordered[endIndex].t) {
      gaps.add(gap);
    }
    i = j + 1;
  }

  final inside = ordered.sublist(startIndex, endIndex + 1);
  final startSeconds = inside.first.t;
  final endSeconds = inside.last.t;
  if (endSeconds <= startSeconds) return null;
  final window = GasUseWindow(
    startSeconds: startSeconds,
    endSeconds: endSeconds,
    avgDepth: 0,
    gaps: gaps,
  );
  final avgDepth = gaps.isEmpty
      ? timeWeightedMean(inside, time: (s) => s.t, value: (s) => s.d)
      : timeWeightedMeanAcross(
          inside,
          windows: window.intervals,
          time: (s) => s.t,
          value: (s) => s.d,
        );
  if (avgDepth == null) return null;

  return GasUseWindow(
    startSeconds: startSeconds,
    endSeconds: endSeconds,
    avgDepth: avgDepth,
    gaps: gaps,
  );
}
