import 'package:submersion/features/species_id/presentation/providers/label_providers.dart';
import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/diver_dismissal.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/presentation/editing/photo_sitting_shown.dart';
import 'package:submersion/features/media/presentation/providers/media_diver_dismissal_providers.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/services/diver_rules.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The divers this device's check found on one photo, best first; empty
/// when it was never checked (issue #5887). Auto-disposed: one exists per
/// photo shown. Read again when the checks change.
final diverMarksProvider = FutureProvider.autoDispose
    .family<List<DetectedBox>, String>((ref, mediaId) async {
      final repository = ref.watch(diverMarkRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchChanges());
      return (await repository.checkFor(mediaId))?.marks ?? const [];
    });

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
      for (final d in diverDismissalsShown(ref, mediaId, sitting)) d.box,
    ],
  );
}

/// The photo's found divers an unnamed fish dot gives way to: the shown
/// ones and the named ones, not those only dismissed.
List<DetectedBox> diverMarksHidingFish(
  WidgetRef ref,
  String mediaId,
  EditSession<PhotoRecord>? sitting,
) {
  final marks = ref.watch(diverMarksProvider(mediaId)).value ?? const [];
  if (marks.isEmpty) return const [];
  return fishHidingDiverMarks(
    marks,
    tags: [
      for (final chip in peopleChipsShown(ref, mediaId, sitting)) ?chip.tag.box,
    ],
    dismissals: [
      for (final d in diverDismissalsShown(ref, mediaId, sitting)) d.box,
    ],
  );
}

/// The photo's dismissals as the viewer shows them: the open [sitting]'s,
/// held ones included, else the stored ones.
List<DiverDismissal> diverDismissalsShown(
  WidgetRef ref,
  String mediaId,
  EditSession<PhotoRecord>? sitting,
) {
  final stored = ref.watch(diverDismissalsProvider(mediaId)).value ?? const [];
  if (!sittingIsOver(sitting, mediaId)) return stored;
  final held = sitting!.working.diverDismissals;
  return [
    ...stored,
    for (final d in held)
      if (!stored.any((s) => s.id == d.id)) d,
  ];
}

/// The photo's found divers whose name pill a people tag is (issue #5887,
/// [diverPillTags]), each with that tag's chip: drawn with the person's
/// name in a pill, as a named animal is, in place of the tag's box.
List<({DetectedBox mark, MediaPersonChip chip})> namedDiverMarksShown(
  WidgetRef ref,
  String mediaId,
  EditSession<PhotoRecord>? sitting,
) {
  final marks = ref.watch(diverMarksProvider(mediaId)).value ?? const [];
  if (marks.isEmpty) return const [];
  final chips = [
    for (final chip in peopleChipsShown(ref, mediaId, sitting))
      if (chip.tag.box != null) chip,
  ];
  final pills = diverPillTags(marks, [for (final c in chips) c.tag.box!]);
  return [
    for (final MapEntry(key: m, value: t) in pills.entries)
      (mark: marks[m], chip: chips[t]),
  ];
}

/// Whether the viewer draws named divers as name pills here (issue #5887):
/// the diver layer is built ([layerBuilt]: the page on screen, not hidden),
/// animal labels are shown and not turned off, and diver finding is on. A
/// people tag's box gives way to a pill only then; otherwise the box stays,
/// so a name never goes out of sight.
bool diverNamesDrawn(WidgetRef ref, {required bool layerBuilt}) =>
    layerBuilt &&
    marineLifeLabelsShown &&
    diverDetectionEnabled &&
    ref.watch(labelModeNotifierProvider) != LabelMode.off;
