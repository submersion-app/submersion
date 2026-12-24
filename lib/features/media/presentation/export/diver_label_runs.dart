import 'dart:math' as math;
import 'dart:ui';

import 'package:submersion/features/media/domain/overlay_export/exported_divers.dart';
import 'package:submersion/features/media/presentation/export/species_label_runs.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';

/// One named diver's name through a stretch of an exported clip where it
/// stays the same name on the same side of them (issue #5887): drawn from
/// [startMs] up to [endMs], moving between [keys].
///
/// Unlike a species name it never fades: the player's diver layer shows a
/// name as long as the diver is in view, and the export matches it.
class DiverLabelRun {
  const DiverLabelRun({
    required this.name,
    required this.keys,
    required this.startMs,
    required this.endMs,
  });

  final String name;
  final List<LabelKey> keys;
  final int startMs;
  final int endMs;
}

/// The named divers in view at [ms], each with its name and where it is
/// drawn on the [frame] (output pixels, [scale] per logical one): what
/// [diverLabelRuns] keys, and what the export sheet's preview draws. A
/// diver's box is smoothed as the player's diver labels smooth it.
List<(String, LabelKey)> diverKeysAt({
  required List<ExportedDiverTrack> tracks,
  required int ms,
  required Size frame,
  required double scale,
}) => [
  for (final track in tracks)
    if (track.nameAt(ms) case final name?)
      if (smoothedPathBoxAt(track.path, ms) case final box?)
        (name, labelKeyFor(box, ms, frame: frame, scale: scale)),
];

/// The names of named divers an exported video carries, keyed every
/// [stepMs]. A run ends where its diver goes out of view, its pill moves to
/// the other side of them (so it is never drawn sliding through the
/// diver), or the name changes (a second tag on the same diver).
///
/// Where the diver comes into or goes out of view, the run starts and ends
/// with the tracked stretch itself, its first and last sample, not on the
/// step's beat: a name never shows before the diver is tracked or after
/// the tracker stops, as at a crossing it could not follow.
List<DiverLabelRun> diverLabelRuns({
  required List<ExportedDiverTrack> tracks,
  required int clipMs,
  required Size frame,
  required double scale,
  int stepMs = 100,
}) {
  final runs = <DiverLabelRun>[];
  for (final track in tracks) {
    String? name;
    var keys = <LabelKey>[];
    var startMs = 0;
    var inView = false;
    void close({required bool leavesView}) {
      if (keys.isEmpty) return;
      final last = keys.last.ms;
      var endMs = last + stepMs;
      if (leavesView) {
        endMs = math.min(endMs, _stretchAround(track.path, last).$2 + 1);
      }
      if (clipMs > 0) endMs = endMs.clamp(0, clipMs);
      runs.add(
        DiverLabelRun(name: name!, keys: keys, startMs: startMs, endMs: endMs),
      );
      keys = <LabelKey>[];
    }

    for (var ms = 0; ms < clipMs; ms += stepMs) {
      final box = smoothedPathBoxAt(track.path, ms);
      final here = box == null ? null : track.nameAt(ms);
      if (box == null || here == null) {
        close(leavesView: true);
        inView = false;
        continue;
      }
      final key = labelKeyFor(box, ms, frame: frame, scale: scale);
      if (keys.isNotEmpty &&
          (keys.last.pillBelow != key.pillBelow || here != name)) {
        close(leavesView: false);
      }
      if (keys.isEmpty) {
        // Handed over in view, the next run takes up at once; come into
        // view, it starts with the stretch's first sample.
        startMs = inView ? ms : math.max(0, _stretchAround(track.path, ms).$1);
      }
      name = here;
      keys.add(key);
      inView = true;
    }
    close(leavesView: true);
  }
  runs.sort((a, b) => a.startMs.compareTo(b.startMs));
  return runs;
}

/// The first and last sample times of the unbroken stretch of [path]
/// around [ms], which lies within it: neighbouring samples no further
/// apart than a label rides over ([labelMaxGapMs]).
(int, int) _stretchAround(List<TrackSample> path, int ms) {
  var at = 0;
  while (at + 1 < path.length && path[at + 1].ms <= ms) {
    at++;
  }
  var first = at;
  while (first > 0 && path[first].ms - path[first - 1].ms <= labelMaxGapMs) {
    first--;
  }
  var last = at;
  while (last + 1 < path.length &&
      path[last + 1].ms - path[last].ms <= labelMaxGapMs) {
    last++;
  }
  return (path[first].ms, path[last].ms);
}

/// The names of named divers an exported photo carries: one run each,
/// with a single key at the diver's box.
List<DiverLabelRun> photoDiverRuns({
  required List<ExportedDiverMark> marks,
  required Size frame,
  required double scale,
}) => [
  for (final mark in marks)
    DiverLabelRun(
      name: mark.name,
      keys: [labelKeyFor(mark.box, 0, frame: frame, scale: scale)],
      startMs: 0,
      endMs: 1,
    ),
];
