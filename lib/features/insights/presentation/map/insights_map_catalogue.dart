import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/area_totals_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/buddies_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/chambers_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/coverage_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/current_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/density_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/dive_centres_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/entry_exit_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/findings_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/gps_tracks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/grid_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/incidents_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/journey_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/landmarks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/photo_density_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/photos_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/planned_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/records_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/seasons_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/sightings_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/trips_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/undived_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/underwater_routes_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/wind_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/wish_list_layer.dart';

/// Every Insights map layer, in the order the layers panel lists them
/// within its sections. A new layer is added here and nowhere else.
const List<InsightsMapLayer> kInsightsMapLayers = [
  // Your dives
  SitesLayer(),
  DensityLayer(),
  GridLayer(),
  AreaTotalsLayer(),
  JourneyLayer(),
  SeasonsLayer(),
  BuddiesLayer(),
  CurrentLayer(),
  WindLayer(),
  EntryExitLayer(),
  RecordsLayer(),
  PlannedLayer(),
  IncidentsLayer(),
  FindingsLayer(),
  // Tracks and trips
  GpsTracksLayer(),
  UnderwaterRoutesLayer(),
  CoverageLayer(),
  TripsLayer(),
  // Life and photos
  SightingsLayer(),
  PhotosLayer(),
  PhotoDensityLayer(),
  // Places
  DiveCentresLayer(),
  ChambersLayer(),
  WishListLayer(),
  UndivedLayer(),
  LandmarksLayer(),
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
