import 'dart:math' as math;

import 'package:submersion/features/species_id/domain/services/track_labels.dart';

/// How long each step of an exported name's fade lasts (issue #5375):
/// about one frame of a 30 fps video, so the steps read as a fade.
const int exportFadeSliceMs = 30;

/// How many strengths an exported name is drawn at: the native compositors
/// draw a picture only in full, so a fade is the same picture pre-drawn at
/// 1 / [exportFadeLevels], 2 / [exportFadeLevels] and so on, up to full.
const int exportFadeLevels = 5;

/// A stretch of an exported run drawn at one strength: from [startMs] up to
/// [endMs], at [level] of [exportFadeLevels] ([exportFadeLevels] is full).
typedef FadeSlice = ({int startMs, int endMs, int level});

/// How to draw a name's run from [startMs] up to [endMs] at the strengths
/// the viewer draws it (issue #5375): [fadeOpacity] over the track's
/// stretch from [stretchStartMs] to [stretchEndMs], in steps.
///
/// Inside the fade windows (the stretch's first and last [labelFadeMs]) the
/// run is cut every [sliceMs] from the window's start, so the steps fall on
/// the same moments whichever run they land in; elsewhere it is one slice.
/// Each slice takes the step nearest the strength at its dimmer end, so
/// nothing is drawn on the stretch's first or last moment, as in the
/// viewer. A slice at no strength is left out, and neighbours at the same
/// step are joined.
List<FadeSlice> labelFadeSlices({
  required int startMs,
  required int endMs,
  required int stretchStartMs,
  required int stretchEndMs,
  int sliceMs = exportFadeSliceMs,
  int levels = exportFadeLevels,
}) {
  assert(sliceMs > 0, 'a fade is cut into slices of some length');
  assert(levels > 0, 'a fade has at least one strength');
  if (endMs <= startMs) return const [];
  final cuts = <int>{startMs, endMs};
  void cutWindow(int from, int to) {
    for (var ms = from; ms < to; ms += sliceMs) {
      if (ms > startMs && ms < endMs) cuts.add(ms);
    }
    if (to > startMs && to < endMs) cuts.add(to);
  }

  cutWindow(stretchStartMs, stretchStartMs + labelFadeMs);
  cutWindow(stretchEndMs - labelFadeMs, stretchEndMs);
  final at = cuts.toList()..sort();
  final slices = <FadeSlice>[];
  for (var k = 1; k < at.length; k++) {
    final from = at[k - 1];
    final to = at[k];
    // The dimmer end's strength: a slice touching the stretch's first or
    // last moment, where the viewer draws nothing, is left out.
    final dimmer = math.min(
      fadeOpacity(from, stretchStartMs, stretchEndMs),
      fadeOpacity(to, stretchStartMs, stretchEndMs),
    );
    final level = (dimmer * levels).round();
    if (level <= 0) continue;
    final last = slices.isEmpty ? null : slices.last;
    if (last != null && last.level == level && last.endMs == from) {
      slices[slices.length - 1] = (
        startMs: last.startMs,
        endMs: to,
        level: level,
      );
    } else {
      slices.add((startMs: from, endMs: to, level: level));
    }
  }
  return slices;
}
