import 'package:flutter/painting.dart';

/// Colours for tracks drawn over map tiles: GPS and boat tracks, their
/// thumbnails, the tracks overview, underwater routes and the drift line from
/// entry to exit.
///
/// These are fixed and do not follow the theme's brightness, because the map
/// tiles under them do not either: OpenStreetMap, topographic, satellite and
/// nautical tiles look the same in light and dark mode. A track coloured from
/// the theme's `primary` turned light blue in dark mode and vanished into the
/// light blue sea of the OpenStreetMap tiles.
///
/// A coloured line has two edges: a dark [casing] next to the line, then a
/// light [halo] outside that, drawn under it (`MapTrackStyle.underlay`) or
/// carried by the line itself (`MapTrackEdge`). The dark edge reads on light
/// tiles (land, the pale sea of street maps), the light edge on dark ones
/// (satellite sea and forest), so every line keeps an edge on every tile
/// style. A coloured line only has to stand out from its own dark edge,
/// which is why every colour here that is drawn with one is light enough to
/// do so. A dark line ([inactive], [driftLine]) has the light edge alone.
/// The colours also stay out of the blue and cyan hues of water.
abstract final class MapTrackColors {
  /// A track drawn in one colour. Magenta, the colour of a plotted course on
  /// a nautical chart.
  static const Color track = Color(0xFFD81B60);

  /// A track the user has not selected, among several on one map. A neutral
  /// dark grey with only the light [halo] as its edge, so the selected
  /// [track] is the one that stands out.
  static const Color inactive = Color(0xFF4A4A4A);

  /// The dark edge directly under a track line.
  static const Color casing = Color(0xFF1C1B1F);

  /// The light edge outside the [casing], or directly around a dark line
  /// ([inactive], [driftLine]) that has no [casing].
  static const Color halo = Color(0xFFFFFFFF);

  /// The dotted drift line from a dive's entry to its exit.
  static const Color driftLine = Color(0xFF1C1B1F);

  /// Speed colouring: slow (dark green) to fast (yellow). Lightness rises
  /// steadily from end to end, so slow and fast stay apart for a diver who
  /// cannot tell green from red.
  static const (Color, Color) speedRamp = (
    Color(0xFF388E3C),
    Color(0xFFFFEB3B),
  );

  /// The outline of a lake of the 3D lake map, and its light fill: a deep
  /// water blue, unlike the lines above, because it marks the water itself.
  /// Dark, so it reads on the pale water of street maps, with the light
  /// [halo] outside it for satellite water.
  static const Color lakeOutline = Color(0xFF0D3B66);

  /// Elapsed-time colouring: start (light amber) to end (magenta, the
  /// [track] colour). Lightness falls steadily from start to end.
  static const (Color, Color) elapsedRamp = (Color(0xFFFFD54F), track);
}
