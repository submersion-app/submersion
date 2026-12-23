import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/presentation/editing/photo_sitting_shown.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/services/video_diver_rules.dart';
import 'package:submersion/features/species_id/presentation/providers/diver_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The divers this device followed through one video, earliest first;
/// empty when it was never scanned for divers (issue #5887). Read again
/// when its tracks change.
final videoDiverTracksProvider = FutureProvider.autoDispose
    .family<List<DiverTrack>, String>((ref, mediaId) async {
      final repository = ref.watch(diverTrackRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchChanges());
      return repository.tracksFor(mediaId);
    });

/// A video's divers as the viewer shows them (issue #5887): its tracks,
/// the tags that name them (held ones in the open sitting included), and
/// those dismissed.
class VideoDiversShown {
  const VideoDiversShown({
    this.tracks = const {},
    this.names = const {},
    this.dismissed = const {},
    this.chips = const {},
  });

  /// The tracks, by id.
  final Map<String, DiverTrack> tracks;

  /// The tags naming each track, by track id.
  final Map<String, List<MediaPersonTag>> names;

  /// The ids of the tracks a dismissal hides.
  final Set<String> dismissed;

  /// The people chips of the tags, by tag id: who each one names.
  final Map<String, MediaPersonChip> chips;

  /// The divers in view at [ms].
  List<DiverLabel> labelsAt(int ms) => diverLabelsAt(
    tracks.values.toList(),
    names: names,
    dismissed: dismissed,
    ms: ms,
  );

  /// The tags drawn as a diver's name pill at [ms]: only their still box
  /// gives way to the pill. Any other tag keeps its box, so a name the
  /// pills leave out (a second tag on one diver, a diver out of view)
  /// still shows.
  Set<String> pillTagIdsAt(int ms) => {
    for (final label in labelsAt(ms))
      if (label.tag case final tag?) tag.id,
  };
}

/// The divers of the video [mediaId] as the viewer shows them; none with
/// diver finding off.
VideoDiversShown videoDiversShown(
  WidgetRef ref,
  String mediaId,
  EditSession<PhotoRecord>? sitting,
) {
  if (!diverDetectionEnabled) return const VideoDiversShown();
  // With no diver model installed (the pack removed or replaced), stored
  // tracks are not shown either.
  final installed = ref.watch(installedSpeciesPackProvider).value;
  if (installed?.peopleDetectorPath == null) return const VideoDiversShown();
  final tracks = ref.watch(videoDiverTracksProvider(mediaId)).value ?? const [];
  if (tracks.isEmpty) return const VideoDiversShown();
  final chips = peopleChipsShown(ref, mediaId, sitting);
  return VideoDiversShown(
    tracks: {for (final t in tracks) t.id: t},
    names: tagsNamingTracks(tracks, [for (final c in chips) c.tag]),
    dismissed: dismissedTracks(
      tracks,
      diverDismissalsShown(ref, mediaId, sitting),
    ),
    chips: {for (final c in chips) c.tag.id: c},
  );
}
