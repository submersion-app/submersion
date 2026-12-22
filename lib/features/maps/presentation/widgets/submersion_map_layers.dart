import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

import 'package:submersion/core/constants/map_tile_config.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/bathymetry/presentation/depth_contours_layer.dart';
import 'package:submersion/features/maps/data/services/tile_cache_service.dart';
import 'package:submersion/features/maps/domain/map_overlay_scope.dart';
import 'package:submersion/features/maps/presentation/widgets/chart_overlay_layers.dart';
import 'package:submersion/features/maps/presentation/widgets/tile_load_retrier.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

export 'package:submersion/features/maps/domain/map_overlay_scope.dart';

/// The basemap and chart overlays of every map in the app, bottom to top:
/// basemap, its labels layer (Nautical), depth contours, NOAA charts,
/// seamarks. A map adds
/// its own layers (markers, tracks, attribution) after this one.
///
/// One widget for every map, so layer order, the native-zoom cap that keeps
/// Esri Ocean placeholders out of the cache, and the rule that thumbnails
/// show the basemap alone live in one place (issue #5356). A tile that
/// fails, basemap or chart, is loaded again a few times (issue #5442).
class SubmersionMapLayers extends ConsumerStatefulWidget {
  const SubmersionMapLayers({
    super.key,
    required this.overlays,
    this.maxZoomOverride,
    this.tileDisplay = const TileDisplay.fadeIn(),
  });

  /// Which overlays this map may draw. Pass [MapOverlayScope.all] exactly
  /// when the map carries the layers menu.
  final MapOverlayScope overlays;

  /// Caps the basemap's zoom below the style's own maximum (thumbnails).
  final double? maxZoomOverride;

  final TileDisplay tileDisplay;

  @override
  ConsumerState<SubmersionMapLayers> createState() =>
      _SubmersionMapLayersState();
}

class _SubmersionMapLayersState extends ConsumerState<SubmersionMapLayers> {
  final _retrier = TileLoadRetrier();

  @override
  void dispose() {
    _retrier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final overlays = widget.overlays;
    final style = ref.watch(settingsProvider.select((s) => s.mapStyle));
    final nativeMaxZoom = MapTileConfig.nativeMaxZoom(style);
    final showCharts = overlays == MapOverlayScope.all;
    final seamarks =
        showCharts && ref.watch(settingsProvider.select((s) => s.mapSeamarks));
    final noaa =
        showCharts &&
        ref.watch(settingsProvider.select((s) => s.mapNoaaCharts));
    final depthUnit = ref.watch(settingsProvider.select((s) => s.depthUnit));
    final depth =
        overlays != MapOverlayScope.none &&
        ref.watch(
          settingsProvider.select((s) => s.seascapeAppearance.mapDepthOverlay),
        );

    TileLayer basemap(String urlTemplate) => TileLayer(
      urlTemplate: urlTemplate,
      userAgentPackageName: 'app.submersion',
      // Unbounded unless a thumbnail caps it: flutter_map draws nothing past
      // a layer's maxZoom, and most maps zoom further than the style's own
      // maximum (Nautical's 17). maxNativeZoom stretches the last real tiles.
      maxZoom: widget.maxZoomOverride ?? double.infinity,
      maxNativeZoom: nativeMaxZoom,
      tileDisplay: widget.tileDisplay,
      // A failed tile is tried again: by the retrier where it stands, and,
      // on a map that moves, afresh once it has left the view and returns.
      errorTileCallback: _retrier.onTileError,
      evictErrorTileStrategy: EvictErrorTileStrategy.notVisibleRespectMargin,
      tileProvider: TileCacheService.instance.tileProviderFor(
        urlTemplate: urlTemplate,
      ),
    );

    final labels = MapTileConfig.labelsUrlTemplate(style);
    return Stack(
      fit: StackFit.expand,
      children: [
        basemap(MapTileConfig.urlTemplate(style)),
        if (labels != null) basemap(labels),
        if (overlays != MapOverlayScope.none) const DepthContoursLayer(),
        if (noaa)
          noaaChartTileLayer(
            unit: depthUnit,
            overDepth: depth,
            errorTileCallback: _retrier.onTileError,
          ),
        if (seamarks) seamarkTileLayer(errorTileCallback: _retrier.onTileError),
      ],
    );
  }
}
