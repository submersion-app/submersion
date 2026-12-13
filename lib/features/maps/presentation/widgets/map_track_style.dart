import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/theme/map_track_colors.dart';

/// How every map draws a track line, so a track reads the same, and stays
/// readable, on every map and every tile style.
///
/// A line gets a dark edge of [edgeWidth] on each side ([MapTrackColors]
/// explains why). A track drawn in one colour carries the edge as its own
/// border ([line]). A track drawn in several pieces of different colours
/// needs the edge drawn once, underneath all of them ([casings]): flutter_map
/// paints each piece's border just before the piece, so a per-piece border
/// would cut a dark notch into the line wherever the colour changes.
abstract final class MapTrackStyle {
  /// Width of the dark edge on each side of a track line, in pixels.
  static const double edgeWidth = 1.0;

  /// One track line with its edge.
  ///
  /// [cased] false drops the edge, for a muted line that must not compete
  /// with the selected one.
  static Polyline<R> line<R extends Object>({
    required List<LatLng> points,
    required double strokeWidth,
    Color color = MapTrackColors.track,
    bool cased = true,
    R? hitValue,
    StrokePattern pattern = const StrokePattern.solid(),
  }) {
    return Polyline<R>(
      points: points,
      color: color,
      strokeWidth: strokeWidth,
      // flutter_map draws the border stroke at strokeWidth plus this value,
      // so half of it shows on each side of the line.
      borderStrokeWidth: cased ? edgeWidth * 2 : 0,
      borderColor: MapTrackColors.casing,
      strokeCap: StrokeCap.round,
      strokeJoin: StrokeJoin.round,
      pattern: pattern,
      hitValue: hitValue,
    );
  }

  /// The edge for a track drawn in several pieces: one dark line under each
  /// piece, all the same, for a layer drawn below the coloured pieces.
  ///
  /// The lines carry no hit value, so the layer that draws them never
  /// answers a tap meant for the track itself.
  static List<Polyline> casings(
    Iterable<List<LatLng>> pieces, {
    required double strokeWidth,
  }) {
    return [
      for (final points in pieces)
        if (points.isNotEmpty)
          Polyline(
            points: points,
            color: MapTrackColors.casing,
            strokeWidth: strokeWidth + edgeWidth * 2,
            strokeCap: StrokeCap.round,
            strokeJoin: StrokeJoin.round,
          ),
    ];
  }
}
