import 'package:submersion/core/deco/schedule_policy.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';

/// [spans] of one leg, deepest first, with each one shorter than
/// [minSeconds] sharing a line with its neighbour, on what the deeper of
/// the two breathes. A span rounded away to no time is breathed by nobody,
/// so it never decides that.
List<AscentLeg> foldShortSpans(
  List<AscentLeg> spans, {
  required int minSeconds,
}) {
  final lines = <AscentLeg>[];
  for (final span in spans) {
    final below = lines.lastOrNull;
    if (below == null) {
      lines.add(span);
    } else if (below.seconds == 0) {
      lines.last = span;
    } else if (below.seconds < minSeconds || span.seconds < minSeconds) {
      lines.last = _joined(below, span);
    } else {
      lines.add(span);
    }
  }
  return lines;
}

/// [spans] of the leg to the surface, deepest first, joined until the table
/// ends on the minute it would with the leg on one line.
///
/// A line prints at least a minute, and no stop follows this leg to give one
/// back, so a line per short span would print a longer dive than the diver
/// makes. The two neighbours that take the least time together share a line
/// first, the shallower pair of two alike.
///
/// The leg starts at [startSeconds] of run time, after a line printed at
/// [previousMinutes].
List<AscentLeg> foldSurfacingSpans(
  List<AscentLeg> spans, {
  required int startSeconds,
  required int previousMinutes,
}) {
  var lines = foldShortSpans(spans, minSeconds: 1);
  int lastMinute(List<AscentLeg> lines) {
    var minutes = previousMinutes;
    var seconds = startSeconds;
    for (final line in lines) {
      seconds += line.seconds;
      minutes = printedRuntimeMinutes(
        previousMinutes: minutes,
        runtimeSeconds: seconds,
        durationSeconds: line.seconds,
      );
    }
    return minutes;
  }

  if (lines.length < 2) return lines;
  final whole = lastMinute([lines.reduce(_joined)]);
  while (lines.length > 1 && lastMinute(lines) > whole) {
    var at = 0;
    for (var i = 1; i + 1 < lines.length; i++) {
      if (lines[i].seconds + lines[i + 1].seconds <=
          lines[at].seconds + lines[at + 1].seconds) {
        at = i;
      }
    }
    lines = [
      ...lines.take(at),
      _joined(lines[at], lines[at + 1]),
      ...lines.skip(at + 2),
    ];
  }
  return lines;
}

AscentLeg _joined(AscentLeg below, AscentLeg above) => (
  fromDepth: below.fromDepth,
  toDepth: above.toDepth,
  seconds: below.seconds + above.seconds,
);
