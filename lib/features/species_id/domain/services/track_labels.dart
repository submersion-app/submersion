/// Which label each animal gets over a video, and where (issue #4675).
/// Pure functions, so the rules are tested without widgets.
library;

import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';

import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';
import 'package:submersion/features/species_id/domain/services/video_tracker.dart';

enum TrackLabelKind {
  /// The app's confident name: an outlined pill, playing or paused.
  confident,

  /// A name the app could suggest under the confident bar: an outlined
  /// pill, playing or paused (issue #4709).
  suggestion,

  /// The species the diver tagged: a filled pill, playing or paused.
  accepted,

  /// An animal with no name: a plain dot. In [LabelMode.names] only on a
  /// paused video or a photo; in [LabelMode.allLife] always.
  dot,
}

/// One label to draw at one moment.
class TrackLabel extends Equatable {
  const TrackLabel({
    required this.identificationId,
    required this.kind,
    required this.box,
    this.candidate,
    this.speciesId,
    this.opacity = 1,
    this.fadeFromMs,
    this.fadeToMs,
  });

  final String identificationId;
  final TrackLabelKind kind;

  /// Where the animal is at that moment, normalised to the video.
  final IdentificationBox box;

  /// The app's name, for [TrackLabelKind.confident] and
  /// [TrackLabelKind.suggestion].
  final NamedCandidate? candidate;

  /// The tagged species, for [TrackLabelKind.accepted].
  final String? speciesId;

  /// How strongly it is drawn, from 0 to 1: below 1 while it fades in or
  /// out at its track's ends (issue #5375); always 1 on a photo.
  final double opacity;

  /// Where the animal's time in view around the moment begins and ends, its
  /// detections taken together: [opacity] fades over these (issue #5375).
  /// An edge further off than [labelFadeMs] is reported no nearer than
  /// that, as a fade needs no more. Null on a photo.
  final int? fadeFromMs;
  final int? fadeToMs;

  TrackLabel copyWith({
    String? identificationId,
    TrackLabelKind? kind,
    IdentificationBox? box,
    NamedCandidate? Function()? candidate,
    String? Function()? speciesId,
    double? opacity,
    int? fadeFromMs,
    int? fadeToMs,
  }) => TrackLabel(
    identificationId: identificationId ?? this.identificationId,
    kind: kind ?? this.kind,
    box: box ?? this.box,
    candidate: candidate == null ? this.candidate : candidate(),
    speciesId: speciesId == null ? this.speciesId : speciesId(),
    opacity: opacity ?? this.opacity,
    fadeFromMs: fadeFromMs ?? this.fadeFromMs,
    fadeToMs: fadeToMs ?? this.fadeToMs,
  );

  @override
  List<Object?> get props => [
    identificationId,
    kind,
    box,
    candidate,
    speciesId,
    opacity,
    fadeFromMs,
    fadeToMs,
  ];
}

/// The label [track] gets in [mode], or null for none (issue #4825).
///
/// A named animal has its pill in [LabelMode.names] and
/// [LabelMode.allLife] alike. An accepted one whose tag the app applied
/// and the diver has not confirmed ([unconfirmed]) keeps the outlined pill
/// of the app's confident name (issue #4727). On a photo, a tag fills the
/// pill only on a detection the app could suggest or the diver named from
/// the picture: a photo's tag is matched to every detection whose best
/// guess is its species, however weak, and the weak ones draw as unnamed.
///
/// An unnamed animal has a dot. In [LabelMode.allLife], always. In
/// [LabelMode.names], only where the diver can stop and name it: on a
/// paused video, when it looks like something in particular and was
/// followed for [minDotMs] (a fin or a bubble is not), and on a photo,
/// which is always still, when it looks like something in particular.
TrackLabelKind? labelKind(
  MediaIdentification track, {
  required bool playing,
  LabelMode mode = LabelMode.names,
  int minDotMs = 1000,
  bool unconfirmed = false,
}) {
  if (mode == LabelMode.off) return null;
  switch (track.decision) {
    case IdentificationDecision.accepted:
      final sure =
          track.isTrack || track.suggestable || track.claimedSpeciesId != null;
      if (!sure) return _unnamedKind(track, playing, mode, minDotMs);
      return unconfirmed ? TrackLabelKind.confident : TrackLabelKind.accepted;
    case IdentificationDecision.rejected:
      return null;
    case IdentificationDecision.undecided:
      if (track.confident) return TrackLabelKind.confident;
      if (track.suggestable) return TrackLabelKind.suggestion;
      return _unnamedKind(track, playing, mode, minDotMs);
  }
}

/// A dot, or nothing, for an animal with no name to show.
TrackLabelKind? _unnamedKind(
  MediaIdentification found,
  bool playing,
  LabelMode mode,
  int minDotMs,
) {
  if (mode == LabelMode.allLife) return TrackLabelKind.dot;
  if (!found.specific) return null;
  if (!found.isTrack) return TrackLabelKind.dot;
  // Time in view, not the span: a track joined across a moment out of
  // sight is not seen for longer (issue #5120).
  final inView = found.path.isEmpty
      ? found.durationMs
      : seenMs([for (final s in found.path) s.ms]);
  return !playing && inView >= minDotMs ? TrackLabelKind.dot : null;
}

/// Where [track] is at [ms]: its box between the two samples around [ms],
/// in proportion. Null outside the track, and across a gap longer than
/// [maxGapMs], where nothing is known of where it went.
IdentificationBox? boxAt(
  MediaIdentification track,
  int ms, {
  int maxGapMs = 500,
}) {
  if (!track.isTrack) return null;
  return pathBoxAt(track.path, ms, maxGapMs: maxGapMs);
}

/// [boxAt] on a bare [path] (issue #5887): a diver track's.
IdentificationBox? pathBoxAt(
  List<TrackSample> path,
  int ms, {
  int maxGapMs = labelMaxGapMs,
}) => _pathBoxAt(path, ms.toDouble(), maxGapMs);

/// [boxAt] on [path] at a moment between whole milliseconds.
IdentificationBox? _pathBoxAt(List<TrackSample> path, double ms, int maxGapMs) {
  if (!_within(path, ms)) return null;
  return _boxFrom(path, _lastAtOrBefore(path, ms), ms, maxGapMs);
}

bool _within(List<TrackSample> path, double ms) =>
    path.isNotEmpty && ms >= path.first.ms && ms <= path.last.ms;

/// The box at [ms] from [low], the last sample at or before it.
IdentificationBox? _boxFrom(
  List<TrackSample> path,
  int low,
  double ms,
  int maxGapMs,
) {
  final here = path[low];
  if (here.ms == ms || low + 1 >= path.length) return here.box;
  final next = path[low + 1];
  if (next.ms - here.ms > maxGapMs) return null;
  final t = (ms - here.ms) / (next.ms - here.ms);
  double mix(double a, double b) => a + (b - a) * t;
  return IdentificationBox(
    x: mix(here.box.x, next.box.x),
    y: mix(here.box.y, next.box.y),
    width: mix(here.box.width, next.box.width),
    height: mix(here.box.height, next.box.height),
  );
}

/// The index of the last sample at or before [ms], which is within [path],
/// found by halving: smoothing runs it nine times for each fish in view on
/// every frame while the video plays.
int _lastAtOrBefore(List<TrackSample> path, double ms) {
  var low = 0;
  var high = path.length - 1;
  while (low < high) {
    final mid = (low + high + 1) ~/ 2;
    if (path[mid].ms <= ms) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return low;
}

/// How far either side of a moment a label looks to smooth out the
/// detector's noise (issue #4759). From one 250 ms sample to the next, the
/// stored boxes wander off a fish's line by a fiftieth of the frame at the
/// 90th percentile, and by as much as a fifth; a second's window steadies
/// that without trailing far behind a fish that turns.
const int labelSmoothingMs = 500;

/// The longest step between two samples a label rides over (issue #4759):
/// every step the tracker bridges, so a label never blinks out where the
/// fish is still followed. A sample's time is its frame's, which lands off
/// the scan's beat: stored steps over two missed samples reach 764 ms.
const int labelMaxGapMs =
    (VideoTracker.defaultMaxGapSamples + 1) * videoSampleIntervalMs +
    _frameSlackMs;

/// How far a sample's frame time may land from the scan's beat, with room
/// to spare over the 14 ms seen in real logs.
const int _frameSlackMs = 50;

/// Where a label for [track] goes at [ms]: [boxAt], averaged over
/// [radiusMs] either side with the nearest moments counting most. Null
/// where [boxAt] is.
///
/// The window stays the same width both sides, so a fish moving steadily is
/// met exactly rather than led or trailed. Towards the track's ends, and
/// towards a gap longer than [maxGapMs], it narrows smoothly to nothing, so
/// a label never jumps as a sample leaves the window and comes to rest on
/// the last sample seen.
IdentificationBox? smoothedBoxAt(
  MediaIdentification track,
  int ms, {
  int radiusMs = labelSmoothingMs,
  int maxGapMs = labelMaxGapMs,
}) {
  if (!track.isTrack) return null;
  return smoothedPathBoxAt(
    track.path,
    ms,
    radiusMs: radiusMs,
    maxGapMs: maxGapMs,
  );
}

/// [smoothedBoxAt] on a bare [path] (issue #5887): a diver track's.
IdentificationBox? smoothedPathBoxAt(
  List<TrackSample> path,
  int ms, {
  int radiusMs = labelSmoothingMs,
  int maxGapMs = labelMaxGapMs,
}) {
  if (!_within(path, ms.toDouble())) return null;
  final at = _lastAtOrBefore(path, ms.toDouble());
  final centre = _boxFrom(path, at, ms.toDouble(), maxGapMs);
  if (centre == null) return null;
  // The unbroken run of samples around [ms], as far as the window reaches.
  var first = at;
  while (first > 0 &&
      path[first].ms > ms - radiusMs &&
      path[first].ms - path[first - 1].ms <= maxGapMs) {
    first--;
  }
  var last = at;
  while (last + 1 < path.length &&
      path[last].ms < ms + radiusMs &&
      path[last + 1].ms - path[last].ms <= maxGapMs) {
    last++;
  }
  final reach = math.min(
    radiusMs,
    math.min(ms - path[first].ms, path[last].ms - ms),
  );
  if (reach <= 0) return centre;
  // A triangle of weights over evenly spaced moments: [_taps] each side.
  var x = 0.0, y = 0.0, width = 0.0, height = 0.0, total = 0.0;
  void add(IdentificationBox box, double weight) {
    x += box.x * weight;
    y += box.y * weight;
    width += box.width * weight;
    height += box.height * weight;
    total += weight;
  }

  add(centre, _taps + 1);
  for (var k = 1; k <= _taps; k++) {
    final offset = reach * k / _taps;
    final before = _pathBoxAt(path, ms - offset, maxGapMs);
    final after = _pathBoxAt(path, ms + offset, maxGapMs);
    // Every moment in the run has a box while the path is in time order,
    // as every scan stores it; nothing checks a stored one, so a moment
    // without a box stops the window there, both sides alike.
    if (before == null || after == null) break;
    final weight = (_taps + 1 - k).toDouble();
    add(before, weight);
    add(after, weight);
  }
  return IdentificationBox(
    x: x / total,
    y: y / total,
    width: width / total,
    height: height / total,
  );
}

/// How many moments either side of the centre [smoothedBoxAt] averages.
const int _taps = 4;

/// How long a label takes to fade in at the start of its track's stretch,
/// and out at its end (issue #5375), in video time.
const int labelFadeMs = 150;

/// The unbroken stretch of [track]'s path that holds [ms]: from its first
/// sample to its last, broken wherever two samples are further apart than
/// [maxGapMs] (the steps [smoothedBoxAt] rides over). Null outside the
/// path, and inside a longer gap.
({int startMs, int endMs})? visibleStretchAt(
  MediaIdentification track,
  int ms, {
  int maxGapMs = labelMaxGapMs,
}) => _stretchNear(track.path, ms, maxGapMs);

/// [visibleStretchAt] on [path], looking no further than [reachMs] either
/// side of [ms] when it is given: an end further off than that is reported
/// where the look stopped, which is all a fade [reachMs] long needs. The
/// labels ask on every frame, so they never walk a long track end to end.
({int startMs, int endMs})? _stretchNear(
  List<TrackSample> path,
  int ms,
  int maxGapMs, {
  int? reachMs,
}) {
  if (!_within(path, ms.toDouble())) return null;
  final at = _lastAtOrBefore(path, ms.toDouble());
  if (path[at].ms != ms &&
      at + 1 < path.length &&
      path[at + 1].ms - path[at].ms > maxGapMs) {
    return null;
  }
  final from = reachMs == null ? null : ms - reachMs;
  final to = reachMs == null ? null : ms + reachMs;
  var first = at;
  while (first > 0 &&
      (from == null || path[first].ms > from) &&
      path[first].ms - path[first - 1].ms <= maxGapMs) {
    first--;
  }
  var last = at;
  while (last + 1 < path.length &&
      (to == null || path[last].ms < to) &&
      path[last + 1].ms - path[last].ms <= maxGapMs) {
    last++;
  }
  return (startMs: path[first].ms, endMs: path[last].ms);
}

/// How strongly a label is drawn at [ms] in a stretch from [startMs] to
/// [endMs]: rising from 0 to 1 over the first [fadeMs] and falling back to
/// 0 over the last, so it reaches 0 on the stretch's last sample. A
/// stretch shorter than two fades peaks below 1 at its middle.
double fadeOpacity(
  int ms,
  int startMs,
  int endMs, {
  int fadeMs = labelFadeMs,
}) => (math.min(ms - startMs, endMs - ms) / fadeMs).clamp(0.0, 1.0);

/// The labels to draw at [ms] in [mode]: one per visible animal, the
/// largest first, however many there are (issue #4825).
/// [unconfirmedSpeciesIds] are the video's tags the app applied and the
/// diver has not confirmed (issue #4727).
///
/// Each label carries its [TrackLabel.opacity]: [fadeOpacity] over its
/// track's stretch around [ms] (issue #5375). One at 0 is left out, and an
/// animal followed twice fades as one, over its detections' stretches taken
/// together. A dot shown only while paused is drawn in full.
///
/// [kinds], when given, are the only kinds drawn, chosen before one label
/// an animal is: an animal's other labels lend it nothing.
List<TrackLabel> labelsAt(
  List<MediaIdentification> shown,
  int ms, {
  required bool playing,
  LabelMode mode = LabelMode.names,
  Set<String> unconfirmedSpeciesIds = const {},
  Set<TrackLabelKind>? kinds,
}) {
  final labels = <TrackLabel>[];
  final pausedOnly = <int>{};
  for (final track in shown) {
    if (!track.isTrack) continue;
    final kind = labelKind(
      track,
      playing: playing,
      mode: mode,
      unconfirmed: _unconfirmed(track, unconfirmedSpeciesIds),
    );
    if (kind == null || (kinds != null && !kinds.contains(kind))) continue;
    final box = smoothedBoxAt(track, ms);
    if (box == null) continue;
    final stretch = _stretchNear(
      track.path,
      ms,
      labelMaxGapMs,
      reachMs: labelFadeMs,
    );
    if (stretch == null) continue;
    // A dot shown only on a paused video is drawn in full: the fade is for
    // what appears and disappears during playback.
    final onlyPaused =
        !playing &&
        kind == TrackLabelKind.dot &&
        labelKind(
              track,
              playing: true,
              mode: mode,
              unconfirmed: _unconfirmed(track, unconfirmedSpeciesIds),
            ) !=
            TrackLabelKind.dot;
    final opacity = onlyPaused
        ? 1.0
        : fadeOpacity(ms, stretch.startMs, stretch.endMs);
    // Drawn at 0 a label could still take a tap no one can see.
    if (opacity <= 0) continue;
    if (onlyPaused) pausedOnly.add(labels.length);
    labels.add(
      _label(
        track,
        kind,
        box,
        opacity: opacity,
      ).copyWith(fadeFromMs: stretch.startMs, fadeToMs: stretch.endMs),
    );
  }
  return _oneEach(labels, ms: ms, pausedOnly: pausedOnly);
}

/// The labels to draw on a photo in [mode]: one per animal found on it,
/// the largest first (issue #4825). A photo is a still frame, so it is
/// labelled as a paused video is.
List<TrackLabel> photoLabels(
  List<MediaIdentification> shown, {
  LabelMode mode = LabelMode.names,
  Set<String> unconfirmedSpeciesIds = const {},
}) {
  final labels = <TrackLabel>[];
  for (final found in shown) {
    if (found.isTrack) continue;
    final kind = labelKind(
      found,
      playing: false,
      mode: mode,
      unconfirmed: _unconfirmed(found, unconfirmedSpeciesIds),
    );
    if (kind == null) continue;
    labels.add(_label(found, kind, found.box));
  }
  return _oneEach(labels);
}

/// Whether [found]'s tag is one the app applied and the diver has not
/// confirmed. An animal the diver named from the picture is theirs,
/// whatever the tag.
bool _unconfirmed(MediaIdentification found, Set<String> unconfirmed) =>
    found.decision == IdentificationDecision.accepted &&
    found.claimedSpeciesId == null &&
    unconfirmed.contains(found.decidedSpeciesId);

TrackLabel _label(
  MediaIdentification found,
  TrackLabelKind kind,
  IdentificationBox box, {
  double opacity = 1,
}) => TrackLabel(
  identificationId: found.id,
  kind: kind,
  box: box,
  candidate:
      kind == TrackLabelKind.confident || kind == TrackLabelKind.suggestion
      ? found.top
      : null,
  speciesId: kind == TrackLabelKind.accepted ? found.decidedSpeciesId : null,
  opacity: opacity,
);

/// How much of a smaller box must lie inside a larger one, both named the
/// same, for the two to be taken for one animal (issue #5165): the detector
/// boxes a fish's head or front half as well as the whole fish, and the
/// two overlap by far less than [sameAnimalOverlap] as IoU measures it.
const double sameAnimalContainment = 0.8;

/// [labels] with one label an animal, the largest first.
///
/// Two detections of one animal (a decided row a rescan could not carry,
/// or the tracker splitting a fish) draw one label: the diver's tag first,
/// then the app's surest name, a dot last; of two of a kind, the first
/// stored, but the whole animal over a part of it.
/// They are one animal when they overlap by [sameAnimalOverlap], or when
/// one lies mostly inside the other ([sameAnimalContainment]) and both
/// carry the same name (issue #5165). A different name inside is another
/// animal, such as a cleaner fish on a grouper, and so is a dot.
///
/// On a video ([ms] given) the kept label fades over the animal's time in
/// view, its labels' stretches taken together (issue #5375): handed from one
/// detection to another, the animal neither appeared nor disappeared. The
/// [pausedOnly] labels, drawn in full only while paused, lend nothing.
List<TrackLabel> _oneEach(
  List<TrackLabel> labels, {
  int? ms,
  Set<int> pausedOnly = const {},
}) {
  final rank = [for (var k = 0; k < labels.length; k++) k]
    ..sort((a, b) {
      final byKind = _precedence(
        labels[a].kind,
      ).compareTo(_precedence(labels[b].kind));
      return byKind != 0 ? byKind : a.compareTo(b);
    });
  final kept = <int>[];
  // The animal's time in view, by kept label: the earliest start and the
  // latest end of the stretches of the labels it stands for.
  final span = <int, ({int from, int to})>{};
  void widen(int owner, ({int from, int to}) by) {
    final was = span[owner];
    span[owner] = was == null
        ? by
        : (from: math.min(was.from, by.from), to: math.max(was.to, by.to));
  }

  for (final k in rank) {
    var j = kept.firstWhereOrNull((j) => _sameAnimal(labels[j], labels[k]));
    if (j == null) {
      kept.add(k);
    } else if (_partOf(labels[j], labels[k])) {
      // A part of the animal was kept first: the whole one takes its place
      // (issue #5165). Only by containment, where the outer box is always
      // the larger: two boxes of one animal that merely overlap keep the
      // stored order, so a label never hops between them as they change
      // size from frame to frame.
      // Every other part already kept (a head and a tail) folds in too.
      final parts = [
        for (final p in kept)
          if (p == j ||
              (_sameAnimal(labels[p], labels[k]) &&
                  _partOf(labels[p], labels[k])))
            p,
      ];
      kept[kept.indexOf(j)] = k;
      for (final p in parts) {
        if (p != j) kept.remove(p);
        final had = span.remove(p);
        if (had != null) widen(k, had);
      }
      j = null;
    }
    final from = labels[k].fadeFromMs;
    final to = labels[k].fadeToMs;
    if (from == null || to == null || pausedOnly.contains(k)) continue;
    widen(j ?? k, (from: from, to: to));
  }
  // Largest first; ties keep their stored order (List.sort is not stable).
  kept.sort((a, b) {
    final byArea = labels[b].box.area.compareTo(labels[a].box.area);
    return byArea != 0 ? byArea : a.compareTo(b);
  });
  return [
    for (final k in kept)
      _fadedOver(labels[k], ms, pausedOnly.contains(k) ? null : span[k]),
  ];
}

/// Whether [part], a label kept for an animal, is a part of [whole], a
/// label of the same kind found to be the same animal: inside it, by
/// containment rather than overlap, and smaller.
bool _partOf(TrackLabel part, TrackLabel whole) =>
    part.kind == whole.kind &&
    part.box.iou(whole.box) < sameAnimalOverlap &&
    whole.box.area > part.box.area;

/// Whether [a] and [b] are labels of one animal (see [_oneEach]).
bool _sameAnimal(TrackLabel a, TrackLabel b) {
  if (a.box.iou(b.box) >= sameAnimalOverlap) return true;
  final name = _nameKey(a);
  if (name == null || name != _nameKey(b)) return false;
  final smaller = math.min(a.box.area, b.box.area);
  return smaller > 0 &&
      a.box.intersection(b.box) / smaller >= sameAnimalContainment;
}

/// What [label] calls its animal: the tagged species, or the app's name.
/// Null for a dot, which names nothing.
String? _nameKey(TrackLabel label) => switch (label.kind) {
  TrackLabelKind.accepted => switch (label.speciesId) {
    final id? => 'species:$id',
    null => null,
  },
  TrackLabelKind.confident ||
  TrackLabelKind.suggestion => switch (label.candidate) {
    final c? => 'gbif:${c.candidate.gbifKey}',
    null => null,
  },
  TrackLabelKind.dot => null,
};

/// [label] faded over the animal's time in view [over] at [ms]: as it is
/// on a photo, or when it is a dot drawn in full only while paused.
TrackLabel _fadedOver(TrackLabel label, int? ms, ({int from, int to})? over) {
  if (ms == null || over == null) return label;
  if (over.from == label.fadeFromMs && over.to == label.fadeToMs) return label;
  return label.copyWith(
    opacity: fadeOpacity(ms, over.from, over.to),
    fadeFromMs: over.from,
    fadeToMs: over.to,
  );
}

int _precedence(TrackLabelKind kind) => switch (kind) {
  TrackLabelKind.accepted => 0,
  TrackLabelKind.confident => 1,
  TrackLabelKind.suggestion => 2,
  TrackLabelKind.dot => 3,
};
