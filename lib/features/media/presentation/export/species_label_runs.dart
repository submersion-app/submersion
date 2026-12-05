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
/// [stretchStartMs] and [stretchEndMs] are the ends of the animal's track
/// stretch the run lies in (issue #5375): the name fades in and out there,
/// as in the viewer, and not where a run splits off inside it. Where
/// another detection of the same animal hands the name on, the edge is
/// pushed past the run, as the viewer draws no fade there either.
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
      <
        String,
        ({
          TrackLabel label,
          List<LabelKey> keys,
          ({int startMs, int endMs}) stretch,
          bool carriedOut,
        })
      >{};
  final tracks = {for (final t in shown) t.id: t};

  /// Whether [label] at [ms] is drawn stronger than its own stretch gives:
  /// another detection of the same animal was already shown, or still is,
  /// so the viewer draws no fade there (issue #5375).
  bool carried(TrackLabel label, ({int startMs, int endMs}) stretch, int ms) =>
      label.opacity > fadeOpacity(ms, stretch.startMs, stretch.endMs) + 1e-9;

  void close(String id) {
    final run = open.remove(id);
    if (run == null) return;
    final first = run.keys.first.ms;
    final last = run.keys.last.ms;
    // A run that starts its stretch starts with it, its first key held,
    // so the name fades in from nothing rather than appearing on the
    // step's beat part way through its fade (issue #5375).
    // The step before the first key is outside the stretch, or on its
    // first sample, where a label is not yet drawn.
    final startsStretch = run.stretch.startMs >= first - stepMs;
    final endMs = clipMs > 0 ? (last + stepMs).clamp(0, clipMs) : last + stepMs;
    runs.add(
      LabelRun(
        label: run.label,
        keys: run.keys,
        startMs: startsStretch ? math.max(0, run.stretch.startMs) : first,
        endMs: endMs,
        stretchStartMs: run.stretch.startMs,
        // Handed on to another detection of the animal still shown: no
        // fade out.
        stretchEndMs: run.carriedOut
            ? math.max(run.stretch.endMs, endMs + labelFadeMs)
            : run.stretch.endMs,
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
        open[id] = (
          label: current.label,
          keys: current.keys,
          stretch: current.stretch,
          carriedOut: carried(label, current.stretch, ms),
        );
        continue;
      }
      close(id);
      // A label is drawn only inside its track's stretch.
      final own = visibleStretchAt(tracks[id]!, ms)!;
      final carriedIn = carried(label, own, ms);
      open[id] = (
        label: label,
        keys: [key],
        // Taking over from another detection of the animal already shown:
        // no fade in, and no reaching back to the stretch's start.
        stretch: carriedIn
            ? (
                startMs: math.min(own.startMs, ms - labelFadeMs),
                endMs: own.endMs,
              )
            : own,
        carriedOut: carriedIn,
      );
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
    ))
      if (label.kind == TrackLabelKind.accepted ||
          label.kind == TrackLabelKind.confident)
        (label, _keyAt(label, ms, logical, picture, scale)),
  ];
}

LabelKey _keyAt(
  TrackLabel label,
  int ms,
  Size logical,
  Rect picture,
  double scale,
) {
  final b = label.box;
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
