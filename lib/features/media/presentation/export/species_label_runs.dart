import 'dart:math' as math;
import 'dart:ui';

import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';
import 'package:submersion/features/species_id/presentation/widgets/track_label_view.dart';

/// Where one exported name is at one moment, in output pixels: the dot on
/// the animal and the pill's centre (issue #5143).
class LabelKey {
  const LabelKey({
    required this.ms,
    required this.dot,
    required this.pillCentre,
    required this.pillBelow,
  });

  final int ms;
  final Offset dot;
  final Offset pillCentre;
  final bool pillBelow;
}

/// One animal's name through a stretch of the clip where its pill stays on
/// one side of it: drawn from [startMs] up to [endMs], moving between
/// [keys]. [label] says which name it is.
///
/// [stretchStartMs] and [stretchEndMs] are where the name fades in and out
/// (issue #5375): the animal's time in view, its detections taken
/// together, as in the viewer. Where a run starts or ends with the animal
/// still in view (a pill changing sides, a hand-over between two
/// detections), the edge lies a fade or more past the run, so nothing
/// fades there.
class LabelRun {
  const LabelRun({
    required this.label,
    required this.keys,
    required this.startMs,
    required this.endMs,
    required this.stretchStartMs,
    required this.stretchEndMs,
  });

  final TrackLabel label;
  final List<LabelKey> keys;
  final int startMs;
  final int endMs;
  final int stretchStartMs;
  final int stretchEndMs;
}

/// The names an exported video carries (issue #5143), keyed every [stepMs]
/// on the same smoothed track the viewer's labels follow.
///
/// Only names: the diver's tags (an unconfirmed one the app applied too,
/// [unconfirmedSpeciesIds]) and the app's confident names. Suggestions
/// under the confident bar never leave the app, and an animal with no name
/// gets no dot. The export reads as playing, whatever the viewer's label
/// mode.
///
/// The pill keeps the viewer's geometry: laid out in logical pixels on the
/// [frame] (output pixels) at [scale] output pixels per logical one. A pill
/// that moves to the other side of its animal starts a new run, so it is
/// never drawn sliding through the animal; so does a step the animal is out
/// of sight.
List<LabelRun> speciesLabelRuns({
  required List<MediaIdentification> shown,
  required Set<String> unconfirmedSpeciesIds,
  required int clipMs,
  required Size frame,
  required double scale,
  int stepMs = 100,
}) {
  final runs = <LabelRun>[];
  final open =
      <String, ({TrackLabel label, List<LabelKey> keys, TrackLabel last})>{};

  void close(String id) {
    final run = open.remove(id);
    if (run == null) return;
    final first = run.keys.first.ms;
    final last = run.keys.last.ms;
    // The animal's time in view as the labels saw it (issue #5375). An edge
    // nearer than a fade is where it came into view or left it; one
    // further off was a pill changing sides or a hand-over between two
    // detections of the animal, where nothing fades.
    final fadeFrom = run.label.fadeFromMs!;
    final fadeTo = run.last.fadeToMs!;
    // A run that starts the animal's time in view starts with it, its
    // first key held, so the name fades in from nothing rather than
    // appearing on the step's beat part way through its fade. The step
    // before the first key is outside it, or on its first moment, where a
    // label is not yet drawn.
    final startsInView = fadeFrom >= first - stepMs;
    final leavesView = fadeTo - last < labelFadeMs;
    final endMs = clipMs > 0 ? (last + stepMs).clamp(0, clipMs) : last + stepMs;
    runs.add(
      LabelRun(
        label: run.label,
        keys: run.keys,
        startMs: startsInView ? math.max(0, fadeFrom) : first,
        endMs: endMs,
        stretchStartMs: fadeFrom,
        stretchEndMs: leavesView
            ? fadeTo
            : math.max(fadeTo, endMs + labelFadeMs),
      ),
    );
  }

  for (var ms = 0; ms < clipMs; ms += stepMs) {
    final seen = <String>{};
    for (final (label, key) in labelKeysAt(
      shown: shown,
      unconfirmedSpeciesIds: unconfirmedSpeciesIds,
      ms: ms,
      frame: frame,
      scale: scale,
    )) {
      final id = label.identificationId;
      seen.add(id);
      final current = open[id];
      if (current != null &&
          current.keys.last.pillBelow == key.pillBelow &&
          current.label.kind == label.kind &&
          current.keys.last.ms == ms - stepMs) {
        current.keys.add(key);
        open[id] = (label: current.label, keys: current.keys, last: label);
        continue;
      }
      close(id);
      open[id] = (label: label, keys: [key], last: label);
    }
    for (final id in open.keys.where((id) => !seen.contains(id)).toList()) {
      close(id);
    }
  }
  for (final id in open.keys.toList()) {
    close(id);
  }
  runs.sort((a, b) => a.startMs.compareTo(b.startMs));
  return runs;
}

/// The exported names on a video at [ms], each with where it is drawn
/// on the [frame] (output pixels, [scale] per logical one): what
/// [speciesLabelRuns] keys, and what the export sheet's preview draws.
List<(TrackLabel, LabelKey)> labelKeysAt({
  required List<MediaIdentification> shown,
  required Set<String> unconfirmedSpeciesIds,
  required int ms,
  required Size frame,
  required double scale,
}) {
  final logical = Size(frame.width / scale, frame.height / scale);
  final picture = Offset.zero & logical;
  return [
    for (final label in labelsAt(
      shown,
      ms,
      playing: true,
      mode: LabelMode.names,
      unconfirmedSpeciesIds: unconfirmedSpeciesIds,
      // Chosen before one label an animal is, so a suggestion the export
      // never draws lends a name no strength (issue #5375).
      kinds: const {TrackLabelKind.accepted, TrackLabelKind.confident},
    ))
      (label, _keyAt(label, ms, logical, picture, scale)),
  ];
}

LabelKey _keyAt(
  TrackLabel label,
  int ms,
  Size logical,
  Rect picture,
  double scale,
) => _keyFor(label.box, ms, logical, picture, scale);

/// Where a name for something at [box] is drawn at [ms] on the [frame]
/// (output pixels, [scale] per logical one): its dot and its pill's
/// centre, laid out as the viewer lays out a label. Species and divers
/// (issue #5887) share it, so both sit where the viewer draws them.
LabelKey labelKeyFor(
  IdentificationBox box,
  int ms, {
  required Size frame,
  required double scale,
}) {
  final logical = Size(frame.width / scale, frame.height / scale);
  return _keyFor(box, ms, logical, Offset.zero & logical, scale);
}

LabelKey _keyFor(
  IdentificationBox b,
  int ms,
  Size logical,
  Rect picture,
  double scale,
) {
  final at = TrackLabelGeometry.of(
    Rect.fromLTWH(
      b.x * logical.width,
      b.y * logical.height,
      b.width * logical.width,
      b.height * logical.height,
    ),
    picture,
  );
  return LabelKey(
    ms: ms,
    dot: at.dot * scale,
    pillCentre: at.pillCentre * scale,
    pillBelow: at.pillBelow,
  );
}

/// The names an exported photo carries (issue #5143): the same rule as a
/// video's, each a single key at its box.
List<LabelRun> photoLabelRuns({
  required List<MediaIdentification> shown,
  required Set<String> unconfirmedSpeciesIds,
  required Size frame,
  required double scale,
}) {
  final logical = Size(frame.width / scale, frame.height / scale);
  final picture = Offset.zero & logical;
  return [
    for (final label in photoLabels(
      shown,
      mode: LabelMode.names,
      unconfirmedSpeciesIds: unconfirmedSpeciesIds,
    ))
      if (label.kind == TrackLabelKind.accepted ||
          label.kind == TrackLabelKind.confident)
        _photoRun(label, logical, picture, scale),
  ];
}

LabelRun _photoRun(
  TrackLabel label,
  Size logical,
  Rect picture,
  double scale,
) => LabelRun(
  label: label,
  keys: [_keyAt(label, 0, logical, picture, scale)],
  startMs: 0,
  endMs: 1,
  // A photo is still: a stretch reaching a fade past each end never fades.
  stretchStartMs: -labelFadeMs,
  stretchEndMs: 1 + labelFadeMs,
);
