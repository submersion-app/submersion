import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/utils/unit_formatter_settings.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/helpers/media_layout_aspect.dart';
import 'package:submersion/features/media/presentation/pages/trip_photo_viewer_page.dart';
import 'package:submersion/features/media/presentation/providers/media_learned_aspect_provider.dart';
import 'package:submersion/features/media/presentation/providers/media_thumbnail_scale_provider.dart';
import 'package:submersion/features/media/presentation/widgets/justified_media_grid.dart';
import 'package:submersion/features/media/presentation/widgets/justified_media_scroll_view.dart';
import 'package:submersion/features/media/presentation/widgets/media_grid.dart';
import 'package:submersion/features/media/presentation/widgets/media_thumbnail_row_height_builder.dart';
import 'package:submersion/features/media/presentation/widgets/media_thumbnail_wheel_zoom.dart';
import 'package:submersion/features/trips/domain/entities/trip_gallery_group.dart';
import 'package:submersion/features/trips/presentation/providers/trip_media_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_gallery_day_header.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_gallery_dive_header.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Every photo of a trip in justified rows under a header per group (issue
/// #5331), the media library's By dive engine: each photo at its own shape,
/// only the cells near the viewport built, at the library's thumbnail size.
/// A group is a dive, or a run of the photos on the trip itself (issue
/// #1746).
///
/// A header's tap collapses its group to the header alone. Every group opens
/// expanded, and the choice lasts only while the page is open.
class TripGalleryJustifiedView extends ConsumerStatefulWidget {
  const TripGalleryJustifiedView({
    super.key,
    required this.tripId,
    required this.groups,
  });

  final String tripId;

  /// In display order, as [mediaForTripProvider] builds them.
  final List<TripGalleryGroup> groups;

  @override
  ConsumerState<TripGalleryJustifiedView> createState() =>
      _TripGalleryJustifiedViewState();
}

class _TripGalleryJustifiedViewState
    extends ConsumerState<TripGalleryJustifiedView> {
  final Set<String> _collapsed = {};

  void _toggle(String key) {
    setState(() {
      if (!_collapsed.remove(key)) _collapsed.add(key);
    });
  }

  void _open(BuildContext context, MediaItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) =>
            TripPhotoViewerPage(tripId: widget.tripId, initialMediaId: item.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The first layout waits for the learned shapes, as the library's does,
    // so a photo stored sideways never lays out wide and then jumps. A cache
    // that cannot be read loads as empty, so this never waits for good.
    final learned = ref.watch(mediaLearnedAspectsProvider).value;
    if (learned == null) return const SizedBox.shrink();
    final settings = ref.watch(unitFormatterProvider).settings;
    final groups = widget.groups;
    final headerExtent = TripGalleryDiveHeader.extentOf(context);

    return MediaThumbnailWheelZoom(
      child: MediaThumbnailRowHeightBuilder(
        builder: (context, rowHeight) => JustifiedMediaScrollView(
          sectionsFor: (paneWidth) => [
            for (final group in groups)
              JustifiedSection(
                headerExtents: [headerExtent],
                ratios: _collapsed.contains(group.key)
                    ? const []
                    : mediaLayoutRatios(group.items, learned),
              ),
          ],
          rowHeight: rowHeight,
          hasMore: false,
          onLoadMore: () {},
          padding: const EdgeInsets.only(bottom: Spacing.s16),
          cellBuilder: (context, cell) {
            final group = groups[cell.section];
            if (cell.isHeader) {
              final expanded = !_collapsed.contains(group.key);
              void onToggle() => _toggle(group.key);
              return switch (group) {
                DiveGalleryGroup(:final dive) => TripGalleryDiveHeader(
                  dive: dive,
                  photoCount: group.items.length,
                  expanded: expanded,
                  onToggle: onToggle,
                ),
                TripDayGalleryGroup(:final day) => TripGalleryDayHeader(
                  day: day,
                  photoCount: group.items.length,
                  expanded: expanded,
                  onToggle: onToggle,
                ),
              };
            }
            final item = group.items[cell.tile];
            return _GalleryTile(
              key: ValueKey(item.id),
              item: item,
              settings: settings,
              size: cell.size,
              onTap: () => _open(context, item),
              onImageSize: (size) => ref
                  .read(mediaLearnedAspectsProvider.notifier)
                  .report(item, size),
            );
          },
        ),
      ),
    );
  }
}

class _GalleryTile extends StatelessWidget {
  const _GalleryTile({
    super.key,
    required this.item,
    required this.settings,
    required this.size,
    required this.onTap,
    required this.onImageSize,
  });

  final MediaItem item;
  final UnitFormatterSettings settings;
  final Size size;
  final VoidCallback onTap;
  final ValueChanged<Size> onImageSize;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Availability-agnostic on purpose: the tile always tries to render the
    // photo, so a label that read the orphan flag would announce "missing"
    // over a thumbnail the resolver chain just served. When nothing can
    // serve the row, UnavailableMediaPlaceholder carries its own reason.
    final label = item.isVideo
        ? l10n.trips_gallery_thumbnail_video
        : l10n.trips_gallery_thumbnail_photo;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: MediaThumbnailTile(
          item: item,
          settings: settings,
          isSelectionMode: false,
          isSelected: false,
          semanticsLabel: label,
          targetSize: mediaThumbnailDecodeTarget(size),
          onImageSize: onImageSize,
        ),
      ),
    );
  }
}
