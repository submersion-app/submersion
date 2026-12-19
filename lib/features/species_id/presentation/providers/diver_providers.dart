import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/presentation/editing/photo_sitting_shown.dart';
import 'package:submersion/features/media/presentation/providers/media_diver_dismissal_providers.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/services/diver_rules.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The divers this device's check found on one photo, best first; empty
/// when it was never checked (issue #5887). Auto-disposed: one exists per
/// photo shown.
final diverMarksProvider = StreamProvider.autoDispose
    .family<List<DetectedBox>, String>(
      (ref, mediaId) => ref
          .watch(diverMarkRepositoryProvider)
          .watch(mediaId)
          .map((check) => check?.marks ?? const []),
    );

/// The photo's found divers still to be asked about, as the viewer shows
/// them: none covered by a people tag (held ones in the open [sitting]
/// included) or matched by a dismissal.
List<DetectedBox> diverMarksShown(
  WidgetRef ref,
  String mediaId,
  EditSession<PhotoRecord>? sitting,
) {
  final marks = ref.watch(diverMarksProvider(mediaId)).value ?? const [];
  if (marks.isEmpty) return const [];
  return visibleDiverMarks(
    marks,
    tags: [
      for (final chip in peopleChipsShown(ref, mediaId, sitting)) ?chip.tag.box,
    ],
    dismissals: [
      for (final d
          in ref.watch(diverDismissalsProvider(mediaId)).value ?? const [])
        d.box,
    ],
  );
}
