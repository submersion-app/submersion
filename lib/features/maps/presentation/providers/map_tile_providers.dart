import 'package:submersion/core/constants/map_tile_config.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/maps/data/noaa_chart_wms.dart';
import 'package:submersion/features/maps/domain/map_overlay_scope.dart';
import 'package:submersion/features/maps/presentation/widgets/chart_overlay_layers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Provides the current tile URL template based on the selected map style.
final mapTileUrlProvider = Provider<String>((ref) {
  final mapStyle = ref.watch(settingsProvider.select((s) => s.mapStyle));
  return MapTileConfig.urlTemplate(mapStyle);
});

/// Provides the maximum zoom level for the selected map style.
final mapTileMaxZoomProvider = Provider<double>((ref) {
  final mapStyle = ref.watch(settingsProvider.select((s) => s.mapStyle));
  return MapTileConfig.maxZoom(mapStyle).toDouble();
});

/// Provides the attribution string for the selected map style.
final mapTileAttributionProvider = Provider<String>((ref) {
  final mapStyle = ref.watch(settingsProvider.select((s) => s.mapStyle));
  return MapTileConfig.attribution(mapStyle);
});

/// The credits a map shows: its basemap's, then one per chart overlay that
/// is switched on and that [scope] lets the map draw. Depth contours add
/// none; their sources are credited where the seascape shows them.
final mapAttributionsProvider = Provider.family<List<String>, MapOverlayScope>((
  ref,
  scope,
) {
  final style = ref.watch(settingsProvider.select((s) => s.mapStyle));
  final charts = scope == MapOverlayScope.all;
  return [
    MapTileConfig.attribution(style),
    if (charts && ref.watch(settingsProvider.select((s) => s.mapNoaaCharts)))
      kNoaaChartCredit,
    if (charts && ref.watch(settingsProvider.select((s) => s.mapSeamarks)))
      kSeamarkCredit,
  ];
});
