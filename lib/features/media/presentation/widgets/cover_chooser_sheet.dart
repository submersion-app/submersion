import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/foreground_on.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The widest a chooser tile grows before another column is added.
const double _tileExtent = 120;

/// The video badge's scrim, as the picker's video badge draws it.
const double _badgeAlpha = 0.54;

/// The camera mark's size on the video badge.
const double _badgeIconSize = 16;

/// Picks the photo or video to stand for a site, a dive or a trip (issue
/// #2023) from those that may, returning its id, or null when dismissed.
Future<String?> showCoverChooserSheet(
  BuildContext context, {
  required CoverOwner owner,
  required String ownerId,
  String? currentId,
}) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) =>
      CoverChooserSheet(owner: owner, ownerId: ownerId, currentId: currentId),
);

/// The photos and videos that may stand for a record, newest first, as a
/// grid; the current cover is framed, and a video carries a badge.
class CoverChooserSheet extends ConsumerWidget {
  const CoverChooserSheet({
    super.key,
    required this.owner,
    required this.ownerId,
    this.currentId,
  });

  final CoverOwner owner;
  final String ownerId;
  final String? currentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final photos = ref.watch(
      coverCandidatesProvider((owner: owner, ownerId: ownerId)),
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            0,
            Spacing.s16,
            Spacing.s16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.media_cover_chooserTitle,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: Spacing.s12),
              Flexible(
                child: photos.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  // A failed read is not an empty record: "add photos"
                  // would send the diver to import duplicates.
                  error: (_, _) => Text(
                    l10n.media_diveMediaSection_errorLoading,
                    style: theme.textTheme.bodyMedium,
                  ),
                  data: (items) => items.isEmpty
                      ? Text(
                          l10n.media_cover_chooserEmpty,
                          style: theme.textTheme.bodyMedium,
                        )
                      : GridView.builder(
                          shrinkWrap: true,
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: _tileExtent,
                                mainAxisSpacing: Spacing.s4,
                                crossAxisSpacing: Spacing.s4,
                              ),
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            return _CoverChoiceTile(
                              key: ValueKey('cover-choice-${item.id}'),
                              item: item,
                              current: item.id == currentId,
                              onTap: () => Navigator.of(context).pop(item.id),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One choice in the chooser: the photo or video's thumbnail, framed when
/// it is the current cover, with a badge on a video.
class _CoverChoiceTile extends StatelessWidget {
  const _CoverChoiceTile({
    super.key,
    required this.item,
    required this.current,
    required this.onTap,
  });

  final MediaItem item;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // A screen reader hears what each tile is and which is the cover: the
    // badge and the frame say it only to the eye.
    return Semantics(
      container: true,
      button: true,
      selected: current,
      label: item.isVideo
          ? l10n.media_info_typeVideo
          : l10n.media_info_typePhoto,
      child: InkWell(
        onTap: onTap,
        child: ExcludeSemantics(
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: current
                  ? Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: Spacing.s4,
                    )
                  : null,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                MediaItemView(
                  item: item,
                  thumbnail: true,
                  targetSize: const Size(_tileExtent, _tileExtent),
                ),
                if (item.isVideo) const _VideoBadge(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The camera mark on a video's tile, as the media grid draws it, so its
/// poster frame is not taken for a photo (issue #5767).
class _VideoBadge extends StatelessWidget {
  const _VideoBadge();

  @override
  Widget build(BuildContext context) {
    // The badge sits on the picture, whatever its colours, so it takes the
    // scrim in every theme rather than a surface role.
    final scheme = Theme.of(context).colorScheme;
    final scrim = scheme.scrim;
    return PositionedDirectional(
      top: Spacing.s4,
      end: Spacing.s4,
      child: Container(
        padding: const EdgeInsets.all(Spacing.s4),
        decoration: BoxDecoration(
          color: scrim.withValues(alpha: _badgeAlpha),
          borderRadius: BorderRadius.circular(Radii.r4),
        ),
        child: Icon(
          Icons.videocam,
          size: _badgeIconSize,
          color: foregroundOn(scheme, scrim),
        ),
      ),
    );
  }
}
