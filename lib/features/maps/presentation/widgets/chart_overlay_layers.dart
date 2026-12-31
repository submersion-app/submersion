import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/bathymetry/domain/depth_lattice.dart'
    show kDepthMinZoom;
import 'package:submersion/features/maps/data/noaa_chart_wms.dart';
import 'package:submersion/features/maps/data/services/tile_cache_service.dart';

/// OpenSeaMap's seamark layer: transparent tiles of buoys, lights, wrecks
/// and restricted areas. Cached as the diver browses, never downloaded in
/// bulk: OpenSeaMap publishes no bulk policy (issue #5356).
const String kSeamarkUrlTemplate =
    'https://tiles.openseamap.org/seamark/{z}/{x}/{y}.png';

const String kSeamarkCredit = '© OpenSeaMap contributors';

/// Seamark tiles are empty further out than this.
const double kSeamarkMinZoom = 9;
const int _seamarkMaxNativeZoom = 18;

/// NOAA charts are unreadable further out than this.
const double kNoaaChartMinZoom = 8;

/// Seamarks from [kSeamarkMinZoom] in, with no upper limit: past
/// OpenSeaMap's last zoom the layer stretches it, so it never vanishes before
/// the map stops zooming.
///
/// [errorTileCallback] is the map's tile retrier (issue #5442).
TileLayer seamarkTileLayer({ErrorTileCallBack? errorTileCallback}) => TileLayer(
  urlTemplate: kSeamarkUrlTemplate,
  userAgentPackageName: 'app.submersion',
  minZoom: kSeamarkMinZoom,
  maxNativeZoom: _seamarkMaxNativeZoom,
  errorTileCallback: errorTileCallback,
  evictErrorTileStrategy: EvictErrorTileStrategy.notVisibleRespectMargin,
  tileProvider: TileCacheService.instance.tileProviderFor(
    urlTemplate: kSeamarkUrlTemplate,
  ),
);

/// How opaque NOAA charts are drawn over the app's depth contours. NOAA's
/// export paints every pixel of US water, so a solid chart would hide the
/// contours beneath it; at this opacity the depth ramp and contour lines
/// show through while the chart's soundings and symbols stay readable.
const double kNoaaChartOverDepthOpacity = 0.6;

/// NOAA's chart layer, from [kNoaaChartMinZoom] in with no upper limit.
///
/// With [overDepth] (depth contours on beneath it) the layer is see-through
/// wherever the camera is close enough for depth to be drawn
/// ([kDepthMinZoom]); further out, and with depth off, it is solid. The
/// whole layer is composited at once, so tiles overlapping mid-zoom never
/// darken, and the tile layer is built once and handed down as a child, so
/// following the camera rebuilds only the opacity, never the tiles.
///
/// [errorTileCallback] is the map's tile retrier (issue #5442).
Widget noaaChartTileLayer({
  required DepthUnit unit,
  required bool overDepth,
  ErrorTileCallBack? errorTileCallback,
}) => _NoaaChartOpacity(
  overDepth: overDepth,
  child: TileLayer(
    wmsOptions: noaaChartWmsOptions(unit: unit),
    userAgentPackageName: 'app.submersion',
    minZoom: kNoaaChartMinZoom,
    maxNativeZoom: kNoaaChartMaxNativeZoom,
    errorTileCallback: errorTileCallback,
    evictErrorTileStrategy: EvictErrorTileStrategy.notVisibleRespectMargin,
    tileProvider: TileCacheService.instance.tileProviderFor(
      urlTemplate: noaaChartCacheKey(unit),
    ),
  ),
);

class _NoaaChartOpacity extends StatelessWidget {
  const _NoaaChartOpacity({required this.overDepth, required this.child});

  final bool overDepth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final seeThrough = overDepth && MapCamera.of(context).zoom >= kDepthMinZoom;
    // Always an Opacity, so crossing the zoom keeps the tile layer's state;
    // at full opacity it paints its child directly.
    return Opacity(
      opacity: seeThrough ? kNoaaChartOverDepthOpacity : 1,
      child: child,
    );
  }
}
