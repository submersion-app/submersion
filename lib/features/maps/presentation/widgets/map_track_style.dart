import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/theme/map_track_colors.dart';

/// How every map draws a track line, so a track reads the same, and stays
/// readable, on every map and every tile style.
///
/// A map draws a track as two layers: the [underlay], with the edges, and
/// above it the coloured lines from [line]. The edges are a dark one of
/// [edgeWidth] next to the line and a light one of [haloWidth] outside it
/// ([MapTrackColors] explains why both).
///
/// The edges are a layer of their own, not each line's border, for two
/// reasons. flutter_map gives a line only one border colour. And it paints
/// each line's border just before the line, so a track drawn in pieces of
/// different colours would get a dark notch wherever the colour changes. One
/// underlay below all the pieces has no notches.
abstract final class MapTrackStyle {
  /// Width of the dark edge on each side of a track line, in pixels.
  static const double edgeWidth = 1.0;

  /// Width of the light edge on each side, outside the dark one, in pixels.
  static const double haloWidth = 1.0;

  /// Key of the [PolylineLayer] that draws the [underlay], so tests and
  /// callers can tell it from the layer with the coloured lines.
  static const Key underlayKey = ValueKey('map-track-underlay');

  /// One coloured track line, with no edge of its own: the map draws its
  /// edges in the [underlay] layer below it.
  static Polyline<R> line<R extends Object>({
    required List<LatLng> points,
    required double strokeWidth,
    Color color = MapTrackColors.track,
    R? hitValue,
    StrokePattern pattern = const StrokePattern.solid(),
  }) {
    return Polyline<R>(
      points: points,
      color: color,
      strokeWidth: strokeWidth,
      strokeCap: StrokeCap.round,
      strokeJoin: StrokeJoin.round,
      pattern: pattern,
      hitValue: hitValue,
    );
  }

  /// The edges for lines of [strokeWidth] along each of [stretches], for a
  /// layer drawn below the lines themselves.
  ///
  /// Pass each unbroken stretch of a track once, however many coloured
  /// pieces the track has along it: one long line is cheaper to project and
  /// draw than one per piece. All the light edges come first, then all the
  /// dark ones, so where two stretches cross, both dark edges stay on top.
  ///
  /// [darkEdge] false leaves out the dark edge, for a dark line
  /// ([MapTrackColors.inactive], [MapTrackColors.driftLine]) that would not
  /// stand out from it.
  ///
  /// The lines carry no hit value, so the layer that draws them never
  /// answers a tap meant for the track itself.
  static List<Polyline> underlay(
    Iterable<List<LatLng>> stretches, {
    required double strokeWidth,
    bool darkEdge = true,
  }) {
    final drawn = [
      for (final points in stretches)
        if (points.isNotEmpty) points,
    ];
    final edged = darkEdge ? strokeWidth + edgeWidth * 2 : strokeWidth;
    return [
      for (final points in drawn)
        _edge(points, edged + haloWidth * 2, MapTrackColors.halo),
      if (darkEdge)
        for (final points in drawn) _edge(points, edged, MapTrackColors.casing),
    ];
  }

  static Polyline _edge(List<LatLng> points, double width, Color color) {
    return Polyline(
      points: points,
      color: color,
      strokeWidth: width,
      strokeCap: StrokeCap.round,
      strokeJoin: StrokeJoin.round,
    );
  }
}
