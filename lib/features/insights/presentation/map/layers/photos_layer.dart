import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_life_records.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/open_chart_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_life_providers.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_launcher.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Photos layer's id in the catalogue.
const String kPhotosLayerId = 'photos';

/// A photo square on the map, and a thumbnail in a spot's card.
const double _markSize = 26;
const double _tileEdge = 64;

/// Where photos and videos were taken: a square with a count at each
/// position, placed as the photo library's own map places them (issue
/// #6086). Thumbnails are in the tap card, not on the map.
class PhotosLayer extends InsightsMapLayer {
  const PhotosLayer({this.openViewer = openLibraryMediaViewer});

  /// Opens a thumbnail in the media viewer; replaced in tests.
  final MediaViewerOpener openViewer;

  @override
  String get id => kPhotosLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.lifeAndPhotos;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 36;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_photos;

  @override
  Widget buildMapLayer(BuildContext context) => const _PhotosMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _PhotosLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _PhotoSpotCard(spotKeys: [key], openViewer: openViewer);

  @override
  Widget buildGroupCard(BuildContext context, List<String> keys) =>
      _PhotoSpotCard(spotKeys: keys, openViewer: openViewer);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapPhotosProvider),
    (data) => data.spots.map((s) => s.position),
  );
}

class _PhotosMapLayer extends ConsumerWidget {
  const _PhotosMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spots = ref.watch(mapPhotosProvider).value?.spots;
    if (spots == null || spots.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final byKey = {for (final s in spots) s.key: s};
    final extent = Size.square(MapMark.extentFor(_markSize));

    String semantics(int count, [String? place]) =>
        l10n.insights_map_semantics_mark(
          l10n.insights_map_layer_photos,
          mapListJoin(l10n, [l10n.insights_map_card_photos(count), ?place]),
        );

    return ClusteredMarksLayer(
      identity: (spots, l10n),
      placement: MapMarkSlot.photos,
      clusterSize: extent,
      marks: [
        for (final spot in spots)
          MapMarkSpec(
            key: spot.key,
            point: spot.position,
            size: extent,
            child: _PhotoMark(
              spotKey: spot.key,
              count: spot.count,
              semanticsLabel: semantics(spot.count),
            ),
          ),
      ],
      // Photos carrying their own GPS position sit a few metres apart, so
      // one dive's can stay merged at any zoom.
      onGroupTap: (keys) => toggleMapGroupSelection(ref, kPhotosLayerId, keys),
      clusterBuilder: (context, keys) {
        final count = keys.fold<int>(
          0,
          (n, key) => n + (byKey[key]?.count ?? 0),
        );
        return MapGroupSelected(
          layerId: kPhotosLayerId,
          keys: keys,
          builder: (context, selected) => MapMark(
            shape: MapMarkShape.square,
            color: MapDataColors.photos,
            size: _markSize,
            label: mapMarkCount(l10n, count),
            selected: selected,
            semanticsLabel: semantics(
              count,
              l10n.insights_map_semantics_area(keys.length),
            ),
          ),
        );
      },
    );
  }
}

/// One spot's square, watching only whether it is the selected one.
class _PhotoMark extends ConsumerWidget {
  const _PhotoMark({
    required this.spotKey,
    required this.count,
    required this.semanticsLabel,
  });

  final String spotKey;
  final int count;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapMark(
    key: ValueKey('photo_mark_$spotKey'),
    shape: MapMarkShape.square,
    color: MapDataColors.photos,
    size: _markSize,
    label: mapMarkCount(context.l10n, count),
    selected: ref.watch(isMapItemSelected(kPhotosLayerId, spotKey)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kPhotosLayerId, spotKey),
  );
}

/// The card of one spot, or of the spots a merged mark holds when there
/// are more than can be spread in place: then it is the card of them all
/// as one spot, with the newest of their photos.
class _PhotoSpotCard extends ConsumerWidget {
  const _PhotoSpotCard({required this.spotKeys, required this.openViewer});

  final List<String> spotKeys;
  final MediaViewerOpener openViewer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapPhotosProvider);
    final spotKey = mapPhotoSpotsKey(spotKeys);
    final spot = mergedMapPhotoSpot(
      spotsForKey(async.value?.spots ?? const [], spotKey),
    );
    if (spot == null) {
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final items = ref.watch(mapPhotoSpotItemsProvider(spotKey)).value;
    final first = spot.first, last = spot.last;
    return MapRecordCard(
      title: l10n.insights_map_card_photos(spot.count),
      facts: [
        if (first != null && last != null)
          units.formatDate(first) == units.formatDate(last)
              ? units.formatDate(first)
              : units.formatDateRange(first, last, l10n: l10n),
      ],
      body: items == null || items.isEmpty
          ? null
          : SizedBox(
              height: _tileEdge,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: Spacing.s8),
                itemBuilder: (context, index) {
                  final item = items[index];
                  return Semantics(
                    button: true,
                    label: l10n.media_map_markerSemantics,
                    child: GestureDetector(
                      key: ValueKey('photo_spot_tile_${item.id}'),
                      onTap: () => openViewer(context, items, item.id),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Radii.r8),
                        child: SizedBox.square(
                          dimension: _tileEdge,
                          child: MediaItemView(
                            item: item,
                            thumbnail: true,
                            targetSize: const Size.square(_tileEdge),
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
      actions: [
        // A spot's dives are the ones in scope (see buildMapPhotos): photos
        // attached only to a site or a trip, or only to a planned or
        // excluded dive, leave nothing to open.
        if (spot.diveIds.isNotEmpty)
          TextButton(
            onPressed: () => openChartDives(
              context,
              ref,
              chart: l10n.insights_map_layer_photos,
              row: l10n.insights_map_card_photos(spot.count),
              load: (repository, diverId, scope) =>
                  repository.getInScopeDiveIdsAmong(
                    spot.diveIds.toList(),
                    diverId: diverId,
                    filter: scope,
                  ),
            ),
            child: Text(l10n.insights_chart_viewDives),
          ),
      ],
    );
  }
}

class _PhotosLegend extends ConsumerWidget {
  const _PhotosLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_photos;
    return MapLegendBlock.async<MapPhotos>(
      title: title,
      value: ref.watch(mapPhotosProvider),
      isEmpty: (data) => data.spots.isEmpty && data.unplaced == 0,
      onRetry: () => ref.invalidate(mapPhotosProvider),
      data: (data) => MapLegendBlock(
        title: title,
        rows: [
          if (data.spots.isNotEmpty)
            (
              const ExcludeSemantics(
                child: MapMark(
                  shape: MapMarkShape.square,
                  color: MapDataColors.photos,
                  size: 16,
                  semanticsLabel: '',
                ),
              ),
              l10n.insights_map_legend_photoSpot,
            ),
        ],
        notes: [
          if (data.unplaced > 0)
            l10n.insights_map_legend_photosOffMap(data.unplaced),
        ],
      ),
    );
  }
}
