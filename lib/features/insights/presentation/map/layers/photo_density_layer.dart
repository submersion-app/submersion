import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/map_life_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/heat_legend_strip.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_life_providers.dart';
import 'package:submersion/features/maps/domain/entities/heat_map_point.dart';
import 'package:submersion/features/maps/presentation/widgets/heat_map_layer.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Photo density layer's id in the catalogue.
const String kPhotoDensityLayerId = 'photoDensity';

/// The heat map's cloud radius and opacity, as Dive density draws it.
const double _radius = 60;
const double _opacity = 0.55;

/// Where the diver takes most photos: the heat map over the Photos layer's
/// spots, each weighted by its count (issue #6086). It reads the same
/// provider as Photos, so both on cost one read. No options and no card.
class PhotoDensityLayer extends InsightsMapLayer {
  const PhotoDensityLayer();

  @override
  String get id => kPhotoDensityLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.lifeAndPhotos;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 12;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_photoDensity;

  @override
  Widget buildMapLayer(BuildContext context) => const _PhotoDensityMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _PhotoDensityLegend();

  /// The spots it is drawn from, as Photos reports them: without them the
  /// page would call a map that shows only this layer empty.
  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapPhotosProvider),
    (data) => data.spots.map((s) => s.position),
  );
}

class _PhotoDensityMapLayer extends ConsumerWidget {
  const _PhotoDensityMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spots = ref.watch(mapPhotosProvider).value?.spots;
    if (spots == null || spots.isEmpty) return const SizedBox.shrink();
    return HeatMapLayer(
      points: [
        for (final spot in spots)
          HeatMapPoint(location: spot.position, weight: spot.count.toDouble()),
      ],
      radius: _radius,
      opacity: _opacity,
    );
  }
}

/// The strip when there are photos to draw, with the count of those that
/// have no position under it, so a diver with only this layer on still
/// learns some photos are missing from it. Otherwise what the Photos
/// layer's block says of the same data (none in this view, the photos with
/// no position, or the failure with a retry), so a diver who switched the
/// layer on is not left wondering whether it worked.
class _PhotoDensityLegend extends ConsumerWidget {
  const _PhotoDensityLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_photoDensity;
    final photos = ref.watch(mapPhotosProvider);
    final drawn = photos.value;
    if (drawn != null && drawn.spots.isNotEmpty) {
      return HeatLegendStrip(
        title: title,
        low: l10n.insights_map_legend_photoDensityLow,
        high: l10n.insights_map_legend_photoDensityHigh,
        notes: [
          if (drawn.unplaced > 0)
            l10n.insights_map_legend_photosOffMap(drawn.unplaced),
        ],
      );
    }
    return MapLegendBlock.async<MapPhotos>(
      title: title,
      value: photos,
      isEmpty: (data) => data.unplaced == 0,
      onRetry: () => ref.invalidate(mapPhotosProvider),
      data: (data) => MapLegendBlock(
        title: title,
        notes: [l10n.insights_map_legend_photosOffMap(data.unplaced)],
      ),
    );
  }
}
