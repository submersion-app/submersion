import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/utils/unit_formatter_settings.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/dive_media_scope.dart';
import 'package:submersion/features/media/presentation/editing/photo_viewer_unlink.dart';
import 'package:submersion/features/media/presentation/helpers/media_layout_aspect.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_launcher.dart';
import 'package:submersion/features/media/presentation/pages/site_media_viewer_page.dart';
import 'package:submersion/features/media/presentation/providers/dive_scoped_media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_learned_aspect_provider.dart';
import 'package:submersion/features/media/presentation/providers/media_thumbnail_scale_provider.dart';
import 'package:submersion/features/media/presentation/providers/site_media_providers.dart';
import 'package:submersion/features/media/presentation/widgets/justified_media_block.dart';
import 'package:submersion/features/media/presentation/widgets/justified_row_packer.dart';
import 'package:submersion/features/media/presentation/widgets/media_grid.dart';
import 'package:submersion/l10n/l10n_extension.dart';

final _log = LoggerService.forClass(DivePhotosCard);

/// The height the card's rows aim for (issue #4741).
const double kDivePhotoRowHeight = 100;

/// The space between the card's tiles, across and down (issue #4741).
const double kDivePhotoGap = 4;

/// The "Media from dives" card (issues #4502, #5365, #1744), showing the
/// photos and videos from the dives in [scope]: those logged at a site, or
/// with a dive center. One justified row of the newest items, flush with the
/// card, and every item in justified rows on "Show all" (issue #4741). Each
/// item keeps its shape.
///
/// The page builds it only when [count] is non-zero. The strip reads a
/// capped query, so opening the page never loads every item; the full
/// chronological list is read only once the diver expands the card or opens
/// an item. Read-only: media is managed on its dives.
class DivePhotosCard extends ConsumerStatefulWidget {
  final DiveMediaScope scope;

  /// How many media items the scope's dives hold, for the title and for
  /// deciding whether "Show all" has anything more to show.
  final int count;

  const DivePhotosCard({super.key, required this.scope, required this.count});

  @override
  ConsumerState<DivePhotosCard> createState() => _DivePhotosCardState();
}

class _DivePhotosCardState extends ConsumerState<DivePhotosCard> {
  /// Page state only: every visit opens on the strip.
  bool _expanded = false;

  /// A site keeps its own providers and viewer (its tests and its viewer's
  /// scopes name them); any other scope reads the scoped ones.
  bool get _isSite => widget.scope.isSite;

  Future<void> _open(
    BuildContext context,
    MediaItem item,
    List<MediaItem> shown,
  ) async {
    if (_isSite) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => SiteMediaViewerPage(
            siteId: widget.scope.id,
            initialMediaId: item.id,
            scope: SiteViewerScope.divePhotos,
          ),
        ),
      );
      return;
    }
    // The viewer pages through every item, not only the strip's: read the
    // whole list now, on the tap. Held for the read, since nothing else may
    // listen to the autoDispose provider while the card is collapsed.
    // A read that fails still opens the viewer, over what the card shows.
    final provider = flatMediaFromDivesProvider(widget.scope);
    final hold = ref.listenManual(provider, (_, _) {});
    List<MediaItem> all;
    try {
      all = await ref.read(provider.future);
    } catch (error, stackTrace) {
      _log.error(
        'Reading the media of dives at ${widget.scope.diveColumn} '
        '${widget.scope.id} failed',
        error: error,
        stackTrace: stackTrace,
      );
      all = shown;
    } finally {
      hold.close();
    }
    if (!context.mounted) return;
    openMediaViewer(
      context,
      all.any((m) => m.id == item.id) ? all : [item],
      item.id,
      unlinkScope: ViewerUnlinkScope.dive,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(unitFormatterProvider).settings;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // The first layout waits for the learned shapes, as the library's does,
    // so a photo stored sideways never lays out wide and then jumps. A cache
    // that cannot be read loads as empty, so this never waits for good.
    final learned = ref.watch(mediaLearnedAspectsProvider).value;
    final id = widget.scope.id;
    final async = switch ((_isSite, _expanded)) {
      (true, true) => ref.watch(flatMediaFromDivesAtSiteProvider(id)),
      (true, false) => ref.watch(recentMediaFromDivesAtSiteProvider(id)),
      (false, true) => ref.watch(flatMediaFromDivesProvider(widget.scope)),
      (false, false) => ref.watch(recentMediaFromDivesProvider(widget.scope)),
    };
    final photos = learned == null ? null : async.value;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final ratios = photos == null
                ? null
                : mediaLayoutRatios(photos, learned!);
            // The strip shows its first row of what it read, and reads at
            // most the query's cap: anything past either needs Show all.
            final hasMore =
                !_expanded &&
                ratios != null &&
                widget.count > _firstRowCount(ratios, width);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.collections_outlined,
                      size: 20,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: Spacing.s8),
                    Expanded(
                      child: Text(
                        context.l10n.media_siteDivePhotos_titleWithCount(
                          widget.count,
                        ),
                        style: textTheme.titleMedium,
                      ),
                    ),
                    if (_expanded || hasMore)
                      TextButton(
                        onPressed: () => setState(() => _expanded = !_expanded),
                        child: Text(
                          _expanded
                              ? context.l10n.media_siteDivePhotos_showLess
                              : context.l10n.media_siteDivePhotos_showAll,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: Spacing.s12),
                _body(context, async, photos, ratios, settings),
              ],
            );
          },
        ),
      ),
    );
  }

  /// How many of [ratios] the strip's one row holds across [width].
  static int _firstRowCount(List<double> ratios, double width) {
    if (ratios.isEmpty || width <= 0) return 0;
    return packJustifiedRows(
      ratios: ratios,
      paneWidth: width,
      targetHeight: kDivePhotoRowHeight,
      gap: kDivePhotoGap,
      minTileWidth: kMediaThumbnailMinTileWidth,
    ).first.count;
  }

  Widget _body(
    BuildContext context,
    AsyncValue<List<MediaItem>> async,
    List<MediaItem>? photos,
    List<double>? ratios,
    UnitFormatterSettings settings,
  ) {
    if (photos != null && ratios != null) {
      return JustifiedMediaBlock(
        ratios: ratios,
        rowHeight: kDivePhotoRowHeight,
        gap: kDivePhotoGap,
        maxRows: _expanded ? null : 1,
        cellBuilder: (context, cell) {
          final item = photos[cell.index];
          return GestureDetector(
            key: ValueKey(item.id),
            onTap: () => _open(context, item, photos),
            child: MediaThumbnailTile(
              item: item,
              settings: settings,
              isSelectionMode: false,
              isSelected: false,
              semanticsLabel:
                  context.l10n.media_siteMediaSection_divePhotoLabel,
              targetSize: mediaThumbnailDecodeTarget(cell.size),
              // Teaches the library a photo's displayed shape, which lays
              // this card out again too.
              onImageSize: (size) => ref
                  .read(mediaLearnedAspectsProvider.notifier)
                  .report(item, size),
            ),
          );
        },
      );
    }
    if (async.hasError) {
      return Text(
        context.l10n.media_diveMediaSection_errorLoading,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.error,
        ),
      );
    }
    return const SizedBox(
      height: kDivePhotoRowHeight,
      child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
    );
  }
}
