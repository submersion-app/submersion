import 'dart:ui';

import 'package:submersion/features/media/domain/overlay_export/exported_divers.dart';
import 'package:submersion/features/media/presentation/export/species_label_runs.dart';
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
    void close() {
      if (keys.isEmpty) return;
      final last = keys.last.ms;
      runs.add(
        DiverLabelRun(
          name: name!,
          keys: keys,
          startMs: keys.first.ms,
          endMs: clipMs > 0 ? (last + stepMs).clamp(0, clipMs) : last + stepMs,
        ),
      );
      keys = <LabelKey>[];
    }

    for (var ms = 0; ms < clipMs; ms += stepMs) {
      final box = smoothedPathBoxAt(track.path, ms);
      if (box == null) {
        close();
        continue;
      }
      final here = track.nameAt(ms);
      if (here == null) {
        close();
        continue;
      }
      final key = labelKeyFor(box, ms, frame: frame, scale: scale);
      if (keys.isNotEmpty &&
          (keys.last.pillBelow != key.pillBelow || here != name)) {
        close();
      }
      name = here;
      keys.add(key);
    }
    close();
  }
  runs.sort((a, b) => a.startMs.compareTo(b.startMs));
  return runs;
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
