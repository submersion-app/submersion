import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/trips/domain/entities/trip_media_preview.dart';
import 'package:submersion/features/trips/presentation/providers/trip_media_providers.dart';

/// Maximum number of thumbnail photos to display in the preview row.
const int _maxVisibleThumbnails = 5;

/// Section widget displaying photos for a trip with preview row.
class TripPhotoSection extends ConsumerWidget {
  final String tripId;
  final VoidCallback? onScanPressed;
  final VoidCallback? onLightroomScanPressed;

  /// Opens the trip's gallery from [context]; null pushes its address, as
  /// always. A trip page that edits in place hands the gallery its sitting
  /// this way (issue #4527).
  final void Function(BuildContext context)? onOpenGallery;

  const TripPhotoSection({
    super.key,
    required this.tripId,
    this.onScanPressed,
    this.onLightroomScanPressed,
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
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header row
            Row(
              children: [
                Icon(Icons.photo_library, size: 20, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  context.l10n.trips_photos_sectionTitle,
                  style: textTheme.titleMedium,
                ),
                const SizedBox(width: 8),
                // Count badge
                mediaCountAsync.when(
                  data: (count) {
                    if (count == 0) return const SizedBox.shrink();
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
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
              ],
            ),
            const SizedBox(height: 16),
            // Content
            previewAsync.when(
              data: (preview) {
                if (preview.mediaCount == 0) {
                  return _EmptyState(onScanPressed: onScanPressed);
                }
                return _PhotoRow(
                  preview: preview,
                  openGallery:
                      onOpenGallery ??
                      (context) => context.push('/trips/$tripId/gallery'),
                );
              },
              loading: () => const SizedBox(
                height: 80,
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

  const _EmptyState({this.onScanPressed});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.photo_camera_outlined,
            size: 48,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.trips_photos_empty_title,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (onScanPressed != null) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onScanPressed,
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(context.l10n.trips_photos_empty_scanButton),
            ),
          ],
        ],
      ),
    );
  }
}

/// Horizontal scrollable row of photo thumbnails.
class _PhotoRow extends StatelessWidget {
  final TripMediaPreview preview;
  final void Function(BuildContext context) openGallery;

  const _PhotoRow({required this.preview, required this.openGallery});

  @override
  Widget build(BuildContext context) {
    final media = preview.earliest(_maxVisibleThumbnails);
    final visibleCount = media.length;
    final remainingCount = preview.mediaCount - visibleCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 80,
          child: Row(
            children: [
              // Photo thumbnails
              Expanded(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: visibleCount + (remainingCount > 0 ? 1 : 0),
                  separatorBuilder: (context, index) =>
                      const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    if (index < visibleCount) {
                      return _PhotoThumbnail(
                        item: media[index],
                        openGallery: openGallery,
                      );
                    }
                    // More indicator
                    return _MoreIndicator(count: remainingCount);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // View All button
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            onPressed: () => openGallery(context),
            child: Text(context.l10n.trips_photos_viewAll),
          ),
        ),
      ],
    );
  }
}

/// Individual photo thumbnail.
class _PhotoThumbnail extends StatelessWidget {
  final MediaItem item;
  final void Function(BuildContext context) openGallery;

  const _PhotoThumbnail({required this.item, required this.openGallery});

  @override
  Widget build(BuildContext context) {
    final semanticsLabel = item.isVideo
        ? context.l10n.trips_photos_thumbnail_video
        : context.l10n.trips_photos_thumbnail_photo;

    return Semantics(
      button: true,
      label: semanticsLabel,
      child: GestureDetector(
        onTap: () => openGallery(context),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 80,
            height: 80,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Thumbnail — MediaItemView dispatches to the correct resolver
                // for the item's sourceType and shows UnavailableMediaPlaceholder
                // for missing assets.
                MediaItemView(
                  item: item,
                  thumbnail: true,
                  // The tile's size in points; the view asks in pixels.
                  targetSize: const Size(80, 80),
                  fit: BoxFit.cover,
                ),

                // Video icon
                if (item.isVideo)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Icon(
                        Icons.videocam,
                        size: 14,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Badge showing "+N" for remaining photos beyond visible limit.
class _MoreIndicator extends StatelessWidget {
  final int count;

  const _MoreIndicator({required this.count});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      label: context.l10n.trips_photos_moreIndicator_semanticLabel(count),
      child: Container(
        width: 80,
        height: 80,
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Center(
          child: Text(
            '+$count',
            style: textTheme.titleMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }
}
