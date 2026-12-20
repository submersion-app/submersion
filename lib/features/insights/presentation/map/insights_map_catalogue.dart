import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/density_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/journey_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_layer.dart';

/// Every Insights map layer, in the order the layers panel lists them. A
/// new layer is added here and nowhere else.
const List<InsightsMapLayer> kInsightsMapLayers = [
  SitesLayer(),
  DensityLayer(),
  JourneyLayer(),
];

/// The ids of the layers that are on when the map first opens.
Set<String> defaultInsightsMapLayers() => {
  for (final l in kInsightsMapLayers)
    if (l.onByDefault) l.id,
};

/// Which layers are on. Session only, like the Insights filter.
final enabledInsightsMapLayersProvider = StateProvider<Set<String>>(
  (ref) => defaultInsightsMapLayers(),
);

/// The layers in [enabled], lowest draw order first.
List<InsightsMapLayer> enabledLayersInDrawOrder(Set<String> enabled) =>
    kInsightsMapLayers.where((l) => enabled.contains(l.id)).toList()
      ..sort((a, b) => a.drawOrder.compareTo(b.drawOrder));
