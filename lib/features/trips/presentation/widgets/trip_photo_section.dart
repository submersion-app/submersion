import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/widgets/immich_scan_icon.dart';
import 'package:submersion/features/media/presentation/helpers/media_layout_aspect.dart';
import 'package:submersion/features/media/presentation/providers/media_learned_aspect_provider.dart';
import 'package:submersion/features/media/presentation/providers/media_thumbnail_scale_provider.dart';
import 'package:submersion/features/media/presentation/widgets/justified_media_block.dart';
import 'package:submersion/features/media/presentation/widgets/media_grid.dart';
import 'package:submersion/features/media/presentation/widgets/media_more_overlay.dart';
import 'package:submersion/features/trips/domain/entities/trip_media_preview.dart';
import 'package:submersion/features/trips/presentation/providers/trip_media_providers.dart';

/// The height the Photos card's strip aims for, as the site page's dive
/// photos strip does (issue #5331).
const double kTripPhotoStripRowHeight = 100;

/// The space between the strip's tiles.
const double kTripPhotoStripGap = Spacing.s4;

/// Section widget displaying photos for a trip with preview row.
class TripPhotoSection extends ConsumerWidget {
  final String tripId;
  final VoidCallback? onScanPressed;
  final VoidCallback? onLightroomScanPressed;

  /// Shown only where an Immich account has its key.
  final VoidCallback? onImmichScanPressed;

  /// Opens the picker to add photos to the trip itself (issue #1746).
  final VoidCallback? onAddPressed;

  /// Opens the trip's gallery from [context]; null pushes its address, as
  /// always. A trip page that edits in place hands the gallery its sitting
  /// this way (issue #4527).
  final void Function(BuildContext context)? onOpenGallery;

  const TripPhotoSection({
    super.key,
    required this.tripId,
    this.onScanPressed,
    this.onLightroomScanPressed,
    this.onImmichScanPressed,
    this.onAddPressed,
    this.onOpenGallery,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mediaCountAsync = ref.watch(mediaCountForTripProvider(tripId));
    final previewAsync = ref.watch(tripMediaPreviewProvider(tripId));
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header row
            Row(
              children: [
                Icon(Icons.photo_library, size: 20, color: colorScheme.primary),
                const SizedBox(width: Spacing.s8),
                Text(
                  context.l10n.trips_photos_sectionTitle,
                  style: textTheme.titleMedium,
                ),
                const SizedBox(width: Spacing.s8),
                // Count badge
                mediaCountAsync.when(
                  data: (count) {
                    if (count == 0) return const SizedBox.shrink();
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Spacing.s8,
                        vertical: Spacing.s2,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(Radii.r12),
                      ),
                      child: Text(
                        '$count',
                        style: textTheme.labelSmall?.copyWith(
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    );
                  },
                  loading: () => const SizedBox.shrink(),
                  error: (error, stack) => const SizedBox.shrink(),
                ),
                const Spacer(),
                if (onAddPressed != null)
                  IconButton(
                    icon: Icon(
                      Icons.add_photo_alternate_outlined,
                      color: colorScheme.primary,
                    ),
                    visualDensity: VisualDensity.compact,
                    tooltip: context.l10n.trips_photos_addPhotos,
                    onPressed: onAddPressed,
                  ),
                // Scan icon button (always visible)
                if (onScanPressed != null)
                  IconButton(
                    icon: Icon(Icons.image_search, color: colorScheme.primary),
                    visualDensity: VisualDensity.compact,
                    tooltip: context.l10n.trips_photos_tooltip_scan,
                    onPressed: onScanPressed,
                  ),
                // Lightroom scan hidden pending Adobe review
                // (lightroomUiEnabled).
                if (lightroomUiEnabled && onLightroomScanPressed != null)
                  IconButton(
                    icon: Icon(
                      Icons.cloud_sync_outlined,
                      color: colorScheme.primary,
                    ),
                    visualDensity: VisualDensity.compact,
                    tooltip: context.l10n.settings_lightroom_scanNow,
                    onPressed: onLightroomScanPressed,
                  ),
                if (onImmichScanPressed != null &&
                    (ref.watch(immichSignedInIdsProvider).value?.isNotEmpty ??
                        false))
                  IconButton(
                    icon: const ImmichScanIcon(),
                    visualDensity: VisualDensity.compact,
                    tooltip: context.l10n.media_immich_scanTooltip,
                    onPressed: onImmichScanPressed,
                  ),
              ],
            ),
            const SizedBox(height: Spacing.s16),
            // Content
            previewAsync.when(
              data: (preview) {
                if (preview.mediaCount == 0) {
                  return _EmptyState(
                    onScanPressed: onScanPressed,
                    onAddPressed: onAddPressed,
                  );
                }
                return _PhotoRow(
                  preview: preview,
                  openGallery:
                      onOpenGallery ??
                      (context) => context.push('/trips/$tripId/gallery'),
                );
              },
              loading: () => const SizedBox(
                height: kTripPhotoStripRowHeight,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              ),
              error: (error, stack) => Text(
                context.l10n.trips_photos_error_loading,
                style: textTheme.bodyMedium?.copyWith(color: colorScheme.error),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Empty state shown when no photos exist for the trip.
class _EmptyState extends StatelessWidget {
  final VoidCallback? onScanPressed;
  final VoidCallback? onAddPressed;

  const _EmptyState({this.onScanPressed, this.onAddPressed});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: Spacing.s24),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(Radii.r8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.photo_camera_outlined,
            size: 48,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: Spacing.s8),
          Text(
            context.l10n.trips_photos_empty_title,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (onScanPressed != null || onAddPressed != null) ...[
            const SizedBox(height: Spacing.s16),
            // Wraps to two lines on a phone in a long locale.
            Wrap(
              alignment: WrapAlignment.center,
              spacing: Spacing.s8,
              runSpacing: Spacing.s8,
              children: [
                if (onScanPressed != null)
                  OutlinedButton.icon(
                    onPressed: onScanPressed,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(context.l10n.trips_photos_empty_scanButton),
                  ),
                if (onAddPressed != null)
                  OutlinedButton.icon(
                    onPressed: onAddPressed,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: Text(context.l10n.trips_photos_addPhotos),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// One justified row of the trip's earliest photos, each at its own shape
/// (issue #5331), then "View All". The last tile shown counts the rest of
/// the trip with a "+N"; every tile opens the gallery.
class _PhotoRow extends ConsumerWidget {
  final TripMediaPreview preview;
  final void Function(BuildContext context) openGallery;

  const _PhotoRow({required this.preview, required this.openGallery});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings = ref.watch(unitFormatterProvider).settings;
    // The first layout waits for the learned shapes, as the library's does,
    // so a photo stored sideways never lays out wide and then jumps.
    final learned = ref.watch(mediaLearnedAspectsProvider).value;
    final media = preview.earliest(tripMediaPreviewLimit);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (learned == null)
          const SizedBox(height: kTripPhotoStripRowHeight)
        else
          JustifiedMediaBlock(
            ratios: mediaLayoutRatios(media, learned),
            rowHeight: kTripPhotoStripRowHeight,
            gap: kTripPhotoStripGap,
            maxRows: 1,
            cellBuilder: (context, cell) {
              final item = media[cell.index];
              // The rest of the trip, not only the rest of the preview.
              final more =
                  cell.hiddenCount > 0 || cell.index == media.length - 1
                  ? preview.mediaCount - (cell.index + 1)
                  : 0;
              final label = item.isVideo
                  ? l10n.trips_photos_thumbnail_video
                  : l10n.trips_photos_thumbnail_photo;
              return ClipRRect(
                key: ValueKey(item.id),
                borderRadius: BorderRadius.circular(Radii.r8),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Under a "+N" the photo is only a backdrop: the count
                    // is the one control a screen reader reaches there.
                    ExcludeSemantics(
                      excluding: more > 0,
                      child: Semantics(
                        button: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => openGallery(context),
                          child: MediaThumbnailTile(
                            item: item,
                            settings: settings,
                            isSelectionMode: false,
                            isSelected: false,
                            semanticsLabel: label,
                            targetSize: mediaThumbnailDecodeTarget(cell.size),
                            onImageSize: (size) => ref
                                .read(mediaLearnedAspectsProvider.notifier)
                                .report(item, size),
                          ),
                        ),
                      ),
                    ),
                    if (more > 0)
                      MediaMoreOverlay(
                        count: more,
                        semanticsLabel: l10n
                            .trips_photos_moreIndicator_semanticLabel(more),
                        onTap: () => openGallery(context),
                      ),
                  ],
                ),
              );
            },
          ),
        const SizedBox(height: Spacing.s12),
        // View All button
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            onPressed: () => openGallery(context),
            child: Text(l10n.trips_photos_viewAll),
          ),
        ),
      ],
    );
  }
}
