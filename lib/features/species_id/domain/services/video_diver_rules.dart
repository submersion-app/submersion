/// Divers in video (issue #5887): when a video is checked for divers, and
/// how its diver tracks are followed.
library;

import 'package:submersion/features/species_id/domain/entities/video_diver_check.dart';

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
