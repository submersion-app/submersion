import 'package:flutter/painting.dart';

/// Colours for tracks drawn over map tiles: GPS and boat tracks, their
/// thumbnails, the tracks overview and the drift line from entry to exit.
///
/// These are fixed and do not follow the theme's brightness, because the map
/// tiles under them do not either: OpenStreetMap, satellite and nautical
/// charts look the same in light and dark mode. A track coloured from the
/// theme's `primary` turned light blue in dark mode and vanished into the
/// light blue sea of the OpenStreetMap tiles.
///
/// Every colour stays out of the blue and cyan hues of water, and every
/// line is drawn over a dark [casing] so it keeps an edge on any tile:
/// light land, blue sea and dark satellite imagery alike.
abstract final class MapTrackColors {
  /// A track drawn in one colour. Magenta, the colour of a plotted course on
  /// a nautical chart.
  static const Color track = Color(0xFFD81B60);

  /// A track the user has not selected, among several on one map. A neutral
  /// dark grey, so the selected [track] is the one that stands out.
  static const Color inactive = Color(0xFF4A4A4A);

  /// The dark outline under every track line.
  static const Color casing = Color(0xFF1C1B1F);

  /// The dotted drift line from a dive's entry to its exit.
  static const Color driftLine = Color(0xFF1C1B1F);

  /// Speed colouring: slow (green) to fast (red-orange).
  static const (Color, Color) speedRamp = (
    Color(0xFF2E7D32),
    Color(0xFFBF360C),
  );

  /// Elapsed-time colouring: start (amber) to end (magenta, the [track]
  /// colour).
  static const (Color, Color) elapsedRamp = (Color(0xFFFFB300), track);
}
