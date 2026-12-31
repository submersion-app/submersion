import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/presentation/providers/diver_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/label_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/identification_labels.dart';
import 'package:submersion/features/species_id/presentation/widgets/photo_label_zoom.dart';
import 'package:submersion/features/species_id/presentation/widgets/track_label_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// A person dot on each diver found on a photo that nobody has named or
/// dismissed, and a person marker with the name in a pill on each one a
/// people tag names (issue #5887), beside the animals' labels and under the same
/// rules: shown with labels, inside the photo's zoom, and taking a tap only
/// on an [editable] photo with its [sitting] open, through the viewer's own
/// tap layer ([identificationLabelTap]).
class PhotoDiverLayer extends ConsumerWidget {
  const PhotoDiverLayer({
    super.key,
    required this.item,
    required this.imageSize,
    required this.zoom,
    this.sitting,
    required this.editable,
    this.bottomInset = 0,
    this.onTapMark,
  });

  final MediaItem item;

  /// The decoded photo's size; null until it is known, when nothing is
  /// drawn.
  final Size? imageSize;
  final ValueListenable<PhotoZoom> zoom;
  final EditSession<PhotoRecord>? sitting;
  final bool editable;
  final double bottomInset;

  /// What a tap on a mark does, given the mark and the open sitting.
  final void Function(DetectedBox mark, EditSession<PhotoRecord> sitting)?
  onTapMark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = imageSize;
    if (!marineLifeLabelsShown || size == null || size.isEmpty) {
      return const SizedBox.shrink();
    }
    if (ref.watch(labelModeNotifierProvider) == LabelMode.off) {
      return const SizedBox.shrink();
    }
    final session = sitting;
    if (session == null || session.isDisposed) return _dots(context, ref, size);
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) => _dots(context, ref, size),
    );
  }

  Widget _dots(BuildContext context, WidgetRef ref, Size size) {
    final marks = diverMarksShown(ref, item.id, sitting);
    final named = namedDiverMarksShown(ref, item.id, sitting);
    if (marks.isEmpty && named.isEmpty) return const SizedBox.shrink();
    final session = sitting;
    final holdIn = editable && session != null && !session.isDisposed
        ? session
        : null;
    final l10n = context.l10n;
    return PhotoLabelZoom(
      zoom: zoom,
      imageSize: size,
      bottomInset: bottomInset,
      builder: (context, picture, floor) => Stack(
        children: [
          // A diver someone named: their name in a pill, as a named animal
          // is labelled, in place of the people tag's box.
          for (final (i, (:mark, :chip)) in named.indexed)
            ...namedDiverLabelParts(
              onScreen: Rect.fromLTWH(
                picture.left + mark.box.x * picture.width,
                picture.top + mark.box.y * picture.height,
                mark.box.width * picture.width,
                mark.box.height * picture.height,
              ),
              picture: picture,
              floor: floor,
              name: chip.tag.isMe
                  ? l10n.media_people_me
                  : (chip.buddyName ?? ''),
              markerKey: ValueKey('photo_diver_marker_$i'),
            ),
          for (final (rank, mark) in marks.indexed)
            Positioned.fromRect(
              rect: touchTarget(
                Offset(
                  picture.left +
                      (mark.box.x + mark.box.width / 2) * picture.width,
                  picture.top +
                      (mark.box.y + mark.box.height / 2) * picture.height,
                ),
              ),
              child: _target(
                key: ValueKey('photo_diver_dot_$rank'),
                label: holdIn != null
                    ? l10n.media_species_unnamedDiver
                    : l10n.media_species_unnamedDiverLocked,
                onTap: holdIn == null
                    ? null
                    : () => onTapMark?.call(mark, holdIn),
              ),
            ),
        ],
      ),
    );
  }

  /// A dot that is a button while it takes taps, marked for the viewer's
  /// tap layer, and see-through to what is under it otherwise.
  Widget _target({
    required Key key,
    required String label,
    required VoidCallback? onTap,
  }) {
    const dot = Center(child: TrackDot(icon: Icons.person));
    if (onTap == null) {
      return IgnorePointer(
        key: key,
        child: Semantics(label: label, child: dot),
      );
    }
    return Semantics(
      key: key,
      button: true,
      label: label,
      onTap: onTap,
      child: MetaData(
        metaData: LabelTap(onTap),
        behavior: HitTestBehavior.opaque,
        child: dot,
      ),
    );
  }
}
