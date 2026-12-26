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

/// [spans] of one leg, deepest first, joined until the table ends on the
/// minute it would with the leg on one line, none of them shorter than
/// [minSeconds] beside a neighbour.
///
/// A line prints at least a minute and moves the printed runtime on by one,
/// so a line per span can print a leg longer than the diver makes it. On the
/// way to a stop that minute comes out of the stop, and on the way to the
/// surface nothing gives it back. The two neighbours that take the least time
/// together share a line first, the shallower pair of two alike.
///
/// The leg starts at [startSeconds] of run time, after a line printed at
/// [previousMinutes], which short legs before it can have put ahead.
List<AscentLeg> foldTravelSpans(
  List<AscentLeg> spans, {
  int minSeconds = 1,
  required int startSeconds,
  required int previousMinutes,
}) {
  var lines = foldShortSpans(spans, minSeconds: minSeconds);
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
