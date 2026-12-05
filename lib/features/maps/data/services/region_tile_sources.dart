import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';

import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/map_tile_config.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/maps/data/noaa_chart_wms.dart';
import 'package:submersion/features/maps/data/services/tile_cache_service.dart'
    show TileDownloadProgress;

/// One tile layer a region download saves (issue #5356): a URL template, or
/// WMS-style options for NOAA's chart export endpoint.
class RegionTileSource {
  /// Names the source: the template itself, or the NOAA cache key, which
  /// carries the depth unit.
  final String cacheKey;
  final String? urlTemplate;
  final WMSTileLayerOptions? wms;

  /// The highest zoom the server has real tiles for; the download stops
  /// there whatever zoom the diver picked.
  final int maxNativeZoom;

  const RegionTileSource.template(this.urlTemplate, {this.maxNativeZoom = 19})
    : cacheKey = urlTemplate ?? '',
      wms = null;

  const RegionTileSource.wms({
    required this.cacheKey,
    required WMSTileLayerOptions options,
    required this.maxNativeZoom,
  }) : wms = options,
       urlTemplate = null;
}

/// The tile layers a region download saves for the diver's map: the
/// basemap (with its labels layer for Nautical, both capped at the style's
/// native zoom) and NOAA charts when that overlay is on. Seamarks are never
/// saved: OpenSeaMap publishes no bulk-download policy, and the tile policy
/// it follows forbids prefetching.
List<RegionTileSource> regionTileSources({
  required MapStyle style,
  required bool noaa,
  required DepthUnit unit,
}) {
  final cap = MapTileConfig.nativeMaxZoom(style);
  final labels = MapTileConfig.labelsUrlTemplate(style);
  return [
    RegionTileSource.template(
      MapTileConfig.urlTemplate(style),
      maxNativeZoom: cap,
    ),
    if (labels != null) RegionTileSource.template(labels, maxNativeZoom: cap),
    if (noaa)
      RegionTileSource.wms(
        cacheKey: noaaChartCacheKey(unit),
        options: noaaChartWmsOptions(unit: unit),
        maxNativeZoom: kNoaaChartMaxNativeZoom,
      ),
  ];
}

/// The zooms a region download fetches for [source] when the diver picked
/// [minZoom] to [maxZoom]: that range cut at the source's native zoom.
///
/// A range wholly above the cap still saves the cap level, since the map
/// shows those zooms by stretching it; dropping the source would leave the
/// region with no tiles of it at all.
({int min, int max}) sourceZoomRange(
  RegionTileSource source,
  int minZoom,
  int maxZoom,
) {
  final cap = source.maxNativeZoom;
  return (min: math.min(minZoom, cap), max: math.min(maxZoom, cap));
}

/// One progress figure across a region's sources, which download one after
/// another into the region's store.
class RegionDownloadTally {
  RegionDownloadTally(List<int> sourceTiles)
    : _sourceTiles = List.unmodifiable(sourceTiles);

  final List<int> _sourceTiles;
  int _finishedTiles = 0;
  int _finishedFailed = 0;
  int _lastFailed = 0;

  int get totalTiles => _sourceTiles.fold(0, (sum, n) => sum + n);

  /// The region's progress while source [index] reports [attempted] tiles.
  TileDownloadProgress progressOf(
    int index, {
    required int attempted,
    required int failed,
    required double tilesPerSecond,
  }) {
    _lastFailed = failed;
    final last = index == _sourceTiles.length - 1;
    return TileDownloadProgress(
      downloadedTiles: _finishedTiles + attempted,
      totalTiles: totalTiles,
      failedTiles: _finishedFailed + failed,
      tilesPerSecond: tilesPerSecond,
      isComplete: last && attempted >= _sourceTiles[index],
    );
  }

  /// Source [index] is done: its tiles count as downloaded from here on.
  void finishSource(int index) {
    _finishedTiles += _sourceTiles[index];
    _finishedFailed += _lastFailed;
    _lastFailed = 0;
  }
}
