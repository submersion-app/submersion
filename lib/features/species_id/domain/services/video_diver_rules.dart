/// Divers in video (issue #5887): when a video is checked for divers, and
/// how its diver tracks are followed.
library;

import 'package:equatable/equatable.dart';

import 'package:submersion/features/media/domain/entities/diver_dismissal.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/video_diver_check.dart';
import 'package:submersion/features/species_id/domain/services/diver_rules.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';

/// The version of how a video's diver tracks are linked, stored in its
/// check so a video checked by an earlier version is checked again. Apart
/// from `videoTrackerVersion`: changing how divers are linked never scans a
/// video for fish again.
const int diverTrackerVersion = 1;

/// How close a second link may score to the one taken before the diver
/// tracker counts itself unsure and ends both tracks (`VideoTracker`'s
/// `unsureMargin`): two divers crossing could otherwise swap, carrying a
/// name onto the wrong one. Tuned on buddy clips.
const double diverUnsureMargin = 0.15;

/// Whether a video needs checking for divers: with a diver model installed
/// ([peopleDetectorId] non-null), it has no check, or one made with another
/// diver model or tracker version, or one that does not cover the whole
/// video.
bool needsVideoDiverScan({
  required VideoDiverCheck? check,
  required String? peopleDetectorId,
}) {
  if (peopleDetectorId == null) return false;
  if (check == null) return true;
  return check.peopleDetectorId != peopleDetectorId ||
      check.trackerVersion != diverTrackerVersion ||
      !check.scanned.isComplete(check.durationMs);
}

/// The tags among [tags] that name each of [tracks], by track id (issue
/// #5887). A tag with a box and a moment names the track it overlaps most
/// there, when that overlap is an IoU of [diverMatchOverlap] or more: a
/// tag made from the diver's dot always does, while a face box inside a
/// diver, perhaps someone behind them, names nobody and keeps its box. The
/// track's box at the moment is worked out between its samples
/// ([pathBoxAt]). A track not in view then, and a tag with no box or no
/// moment, name nothing.
Map<String, List<MediaPersonTag>> tagsNamingTracks(
  List<DiverTrack> tracks,
  List<MediaPersonTag> tags,
) {
  final named = <String, List<MediaPersonTag>>{};
  for (final tag in tags) {
    final face = tag.box;
    final at = tag.videoPosition;
    if (face == null || at == null) continue;
    final box = IdentificationBox(
      x: face.x,
      y: face.y,
      width: face.width,
      height: face.height,
    );
    String? best;
    var bestOverlap = -1.0;
    for (final track in tracks) {
      final there = pathBoxAt(track.path, at.inMilliseconds);
      if (there == null) continue;
      final overlap = box.iou(there);
      if (overlap < diverMatchOverlap - 1e-9) continue;
      if (overlap > bestOverlap) {
        best = track.id;
        bestOverlap = overlap;
      }
    }
    if (best != null) (named[best] ??= []).add(tag);
  }
  return named;
}

/// The tag of [trackTags] whose moment is nearest [ms], the earlier on a
/// tie; null with none.
MediaPersonTag? nameAt(List<MediaPersonTag> trackTags, int ms) =>
    nearestInTime(trackTags, (t) => t.videoPosition?.inMilliseconds, ms);

/// The item of [items] whose moment ([msOf]) is nearest [ms], the earlier
/// on a tie; an item with no moment is skipped, and null comes from none.
T? nearestInTime<T>(Iterable<T> items, int? Function(T) msOf, int ms) {
  T? best;
  int? bestAt;
  int? bestGap;
  for (final item in items) {
    final at = msOf(item);
    if (at == null) continue;
    final gap = (at - ms).abs();
    if (bestGap == null || gap < bestGap || (gap == bestGap && at < bestAt!)) {
      best = item;
      bestAt = at;
      bestGap = gap;
    }
  }
  return best;
}

/// The ids of [tracks] a dismissal hides (issue #5887): one made at a
/// moment of the video hides the one track whose box there overlaps it
/// most, at an IoU of [diverMatchOverlap] or more, as a tag names one; a
/// diver beside the dismissed one stays. A photo's dismissal (no moment)
/// hides no track.
Set<String> dismissedTracks(
  List<DiverTrack> tracks,
  List<DiverDismissal> dismissals,
) {
  final hidden = <String>{};
  for (final d in dismissals) {
    final at = d.videoPosition;
    if (at == null) continue;
    String? best;
    var bestOverlap = -1.0;
    for (final track in tracks) {
      final there = pathBoxAt(track.path, at.inMilliseconds);
      if (there == null) continue;
      final overlap = there.iou(d.box);
      if (overlap < diverMatchOverlap - 1e-9) continue;
      if (overlap > bestOverlap) {
        best = track.id;
        bestOverlap = overlap;
      }
    }
    if (best != null) hidden.add(best);
  }
  return hidden;
}

/// One diver to draw at one moment of a video (issue #5887): where the
/// track is, smoothed as the fish labels are, and the tag that names it,
/// or null for a person dot.
class DiverLabel extends Equatable {
  const DiverLabel({required this.trackId, required this.box, this.tag});

  final String trackId;
  final IdentificationBox box;
  final MediaPersonTag? tag;

  DiverLabel copyWith({
    String? trackId,
    IdentificationBox? box,
    MediaPersonTag? tag,
  }) => DiverLabel(
    trackId: trackId ?? this.trackId,
    box: box ?? this.box,
    tag: tag ?? this.tag,
  );

  @override
  List<Object?> get props => [trackId, box, tag];
}

/// The divers of [tracks] in view at [ms], playing or paused, but those
/// [dismissed] that no tag names (a name beats a dismissal): each named by
/// the tag of [names] nearest in time ([nameAt]).
List<DiverLabel> diverLabelsAt(
  List<DiverTrack> tracks, {
  required Map<String, List<MediaPersonTag>> names,
  required Set<String> dismissed,
  required int ms,
}) => [
  for (final track in tracks)
    if (!dismissed.contains(track.id) || (names[track.id]?.isNotEmpty ?? false))
      if (smoothedPathBoxAt(track.path, ms) case final box?)
        DiverLabel(
          trackId: track.id,
          box: box,
          tag: nameAt(names[track.id] ?? const [], ms),
        ),
];
