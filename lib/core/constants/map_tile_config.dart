import 'package:submersion/core/constants/map_style.dart';

/// Centralized configuration for map tile providers.
class MapTileConfig {
  MapTileConfig._();

  static const String _esriOcean =
      'https://services.arcgisonline.com/ArcGIS/rest/services/Ocean';

  /// Returns the tile URL template for the given [style].
  static String urlTemplate(MapStyle style) {
    return switch (style) {
      MapStyle.openStreetMap =>
        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      MapStyle.openTopoMap => 'https://tile.opentopomap.org/{z}/{x}/{y}.png',
      MapStyle.esriSatellite =>
        'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
      MapStyle.nautical =>
        '$_esriOcean/World_Ocean_Base/MapServer/tile/{z}/{y}/{x}',
    };
  }

  /// The labels drawn above the basemap as a second layer, or null for a
  /// style whose tiles already carry their labels.
  ///
  /// Kept out of [tileUrl]: the 3D seascape drapes the basemap alone, and
  /// place names stretched over terrain are unreadable.
  static String? labelsUrlTemplate(MapStyle style) {
    return switch (style) {
      MapStyle.nautical =>
        '$_esriOcean/World_Ocean_Reference/MapServer/tile/{z}/{y}/{x}',
      _ => null,
    };
  }

  /// Returns the maximum zoom the map may reach with the given [style].
  static int maxZoom(MapStyle style) {
    return switch (style) {
      MapStyle.openStreetMap => 19,
      MapStyle.openTopoMap => 17,
      MapStyle.esriSatellite => 18,
      // Past the native cap the map stretches zoom 13 tiles, so chart
      // overlays can still be read up close.
      MapStyle.nautical => 17,
    };
  }

  /// The highest zoom the tile server has real tiles for.
  ///
  /// Esri Ocean answers zoom 14 and beyond near shore with HTTP 200 and a
  /// "Map data not yet available" picture, which would be cached as if it
  /// were a tile. Nothing may request past this zoom.
  static int nativeMaxZoom(MapStyle style) {
    return switch (style) {
      MapStyle.nautical => 13,
      _ => maxZoom(style),
    };
  }

  /// Returns a concrete tile URL for the given [style], zoom, x, and y
  /// indices. A zoom past [nativeMaxZoom] is answered with the native tile
  /// that contains it.
  static String tileUrl(MapStyle style, int z, int x, int y) {
    final cap = nativeMaxZoom(style);
    final shift = z > cap ? z - cap : 0;
    return urlTemplate(style)
        .replaceFirst('{z}', '${z - shift}')
        .replaceFirst('{x}', '${x >> shift}')
        .replaceFirst('{y}', '${y >> shift}');
  }

  /// Returns the attribution text for the given [style].
  static String attribution(MapStyle style) {
    return switch (style) {
      MapStyle.openStreetMap => '© OpenStreetMap contributors',
      MapStyle.openTopoMap =>
        '© OpenStreetMap contributors, SRTM | Style: © OpenTopoMap (CC-BY-SA)',
      MapStyle.esriSatellite => '© Esri, Maxar, Earthstar Geographics',
      MapStyle.nautical =>
        'Esri, Garmin, GEBCO, NOAA NGDC, and other contributors',
    };
  }
}
