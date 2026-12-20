import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/presentation/editing/photo_sitting_shown.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/services/diver_rules.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';
import 'package:submersion/features/species_id/presentation/providers/diver_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/label_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/identification_labels.dart';
import 'package:submersion/features/species_id/presentation/widgets/photo_label_zoom.dart';
import 'package:submersion/features/species_id/presentation/widgets/suggested_species_section.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

export 'package:submersion/features/species_id/presentation/widgets/photo_label_zoom.dart'
    show PhotoZoom;

/// Name pills and dots over a photo (issue #4825), as a paused video has
/// them: the same painter, the same rules, by the labels mode.
///
/// It sits inside the photo's zoom, so it moves with the photo; [zoom] is
/// how far the photo is zoomed in, and the labels are drawn that much
/// smaller, so they keep their size on screen. A label takes a tap only
/// while the photo is [editable] and its [sitting] open, and then through
/// the viewer's own tap layer ([identificationLabelTap]), which lies over
/// the photo. No pill reaches into the [bottomInset] the viewer's controls
/// cover, so it can be tapped.
class PhotoIdentificationLayer extends ConsumerWidget {
  const PhotoIdentificationLayer({
    super.key,
    required this.item,
    required this.imageSize,
    required this.zoom,
    this.sitting,
    required this.editable,
    this.bottomInset = 0,
  });

  final MediaItem item;

  /// The decoded photo's size; null until it is known, when nothing is
  /// drawn.
  final Size? imageSize;

  /// How far the photo is zoomed in and moved.
  final ValueListenable<PhotoZoom> zoom;

  /// The photo's sitting: its held tags show in the labels before Save.
  final EditSession<PhotoRecord>? sitting;

  /// Whether the viewer allows edits (not a locked photo).
  final bool editable;

  /// How far up from the bottom of the view the viewer's controls reach.
  final double bottomInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = imageSize;
    if (!marineLifeLabelsShown || size == null || size.isEmpty) {
      return const SizedBox.shrink();
    }
    final mode = ref.watch(labelModeNotifierProvider);
    if (mode == LabelMode.off) return const SizedBox.shrink();
    final session = sitting;
    if (session == null || session.isDisposed) {
      return _labels(context, ref, mode, size);
    }
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) => _labels(context, ref, mode, size),
    );
  }

  Widget _labels(
    BuildContext context,
    WidgetRef ref,
    LabelMode mode,
    Size size,
  ) {
    final found = ref.watch(photoDetectionsProvider(item.id)).value ?? const [];
    if (found.isEmpty) return const SizedBox.shrink();
    // What Save would make of the tags shown; the stored decisions until
    // the tags have loaded.
    final tagsKnown =
        sittingIsOver(sitting, item.id) ||
        ref.watch(mediaTagChipsProvider(item.id)).hasValue;
    final shown = tagsKnown
        ? decisionsAsShown(
            decisionsRenamedAsHeld(ref, item.id, sitting, found),
            shownTaggedSpecies(ref, item.id, sitting),
            now: DateTime.now().toUtc(),
          )
        : found;
    // A person dot takes the place of an unnamed fish's dot on the same
    // diver (issue #5887): the animal detectors sometimes box a diver. Once
    // the diver is named, the fish dot stays hidden.
    final divers = diverDetectionEnabled
        ? diverMarksHidingFish(ref, item.id, sitting)
        : const <DetectedBox>[];
    final labels = [
      for (final label in photoLabels(
        shown,
        mode: mode,
        unconfirmedSpeciesIds: {
          for (final chip in speciesChipsShown(ref, item.id, sitting))
            if (chip.unconfirmed) chip.speciesId,
        },
      ))
        if (label.kind != TrackLabelKind.dot ||
            !fishDotHiddenBy(label.box, divers))
          label,
    ];
    if (labels.isEmpty) return const SizedBox.shrink();
    final byId = {for (final i in shown) i.id: i};
    final species = {
      for (final s in ref.watch(allSpeciesProvider).value ?? const <Species>[])
        s.id: s,
    };
    final session = sitting;
    final holdIn = editable && session != null && !session.isDisposed
        ? session
        : null;
    return PhotoLabelZoom(
      zoom: zoom,
      imageSize: size,
      bottomInset: bottomInset,
      builder: (context, picture, floor) => IdentificationLabels(
        labels: labels,
        byId: byId,
        species: species,
        item: item,
        picture: picture,
        floor: floor,
        holdIn: holdIn,
        keyPrefix: 'photo_label',
        tapsByMarker: true,
      ),
    );
  }
}
