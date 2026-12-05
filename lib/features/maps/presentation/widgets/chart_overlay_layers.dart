import 'package:flutter_map/flutter_map.dart';

import 'package:submersion/core/constants/units.dart';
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
const int kNoaaChartMaxNativeZoom = 17;

TileLayer seamarkTileLayer({required double maxZoom}) => TileLayer(
  urlTemplate: kSeamarkUrlTemplate,
  userAgentPackageName: 'app.submersion',
  minZoom: kSeamarkMinZoom,
  maxZoom: maxZoom,
  maxNativeZoom: _seamarkMaxNativeZoom,
  tileProvider: TileCacheService.instance.tileProviderFor(
    urlTemplate: kSeamarkUrlTemplate,
  ),
);

TileLayer noaaChartTileLayer({
  required DepthUnit unit,
  required double maxZoom,
}) => TileLayer(
  wmsOptions: noaaChartWmsOptions(unit: unit),
  userAgentPackageName: 'app.submersion',
  minZoom: kNoaaChartMinZoom,
  maxZoom: maxZoom,
  maxNativeZoom: kNoaaChartMaxNativeZoom,
  tileProvider: TileCacheService.instance.tileProviderFor(
    urlTemplate: noaaChartCacheKey(unit),
  ),
);
