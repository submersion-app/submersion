import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/theme/map_track_colors.dart';

/// An edge a track line drawn in one piece carries itself, as its border
/// ([MapTrackStyle.line]).
enum MapTrackEdge {
  /// No edge of its own: the map draws the line's edges in the
  /// [MapTrackStyle.underlay] layer below it.
  none,

  /// The dark [MapTrackColors.casing], [MapTrackStyle.edgeWidth] wide.
  dark,

  /// The light [MapTrackColors.halo], [MapTrackStyle.haloWidth] wide.
  light,
}

/// How every map draws a track line, so a track reads the same, and stays
/// readable, on every map and every tile style.
///
/// A map draws a track as two layers: the [underlay], with the edges, and
/// above it the coloured lines from [line]. The edges are a dark one of
/// [edgeWidth] next to the line and a light one of [haloWidth] outside it
/// ([MapTrackColors] explains why both).
///
/// The edges are a layer of their own, not each line's border, because
/// flutter_map paints each line's border just before the line, so a track
/// drawn in pieces of different colours would get a dark notch wherever the
/// colour changes. One underlay below all the pieces has no notches.
///
/// A line drawn in one piece can carry one edge itself instead
/// ([MapTrackEdge]): one that must stay above other lines drawn under it, or
/// follow the line's own pattern, as a dotted line's edge must.
abstract final class MapTrackStyle {
  /// Width of the dark edge on each side of a track line, in pixels.
  static const double edgeWidth = 1.0;

  /// Width of the light edge on each side, outside the dark one, in pixels.
  static const double haloWidth = 1.0;

  /// Key of the [PolylineLayer] that draws the [underlay], so tests and
  /// callers can tell it from the layer with the coloured lines.
  static const Key underlayKey = ValueKey('map-track-underlay');

  /// One coloured track line. With the default [edge] it has no edge of its
  /// own, and the map draws its edges in the [underlay] layer below it.
  static Polyline<R> line<R extends Object>({
    required List<LatLng> points,
    required double strokeWidth,
    Color color = MapTrackColors.track,
    MapTrackEdge edge = MapTrackEdge.none,
    R? hitValue,
    StrokePattern pattern = const StrokePattern.solid(),
  }) {
    return Polyline<R>(
      points: points,
      color: color,
      strokeWidth: strokeWidth,
      // flutter_map draws the border at strokeWidth plus this value, so half
      // of it shows on each side of the line.
      borderStrokeWidth: switch (edge) {
        MapTrackEdge.none => 0,
        MapTrackEdge.dark => edgeWidth * 2,
        MapTrackEdge.light => haloWidth * 2,
      },
      borderColor: edge == MapTrackEdge.light
          ? MapTrackColors.halo
          : MapTrackColors.casing,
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
  /// draw than one per piece. Each stretch is one polyline, the dark edge
  /// with the light edge as its border, so its points are projected once.
  /// flutter_map draws a run of polylines of the same style together, every
  /// border first, so where two stretches cross, both dark edges stay on
  /// top of both light ones.
  ///
  /// [darkEdge] false draws the light edge alone: under a line that carries
  /// its dark edge itself ([MapTrackEdge.dark]), with [strokeWidth] taking
  /// in that dark edge, or under a dark line that would not stand out from
  /// a dark edge.
  ///
  /// The lines carry no hit value, so the layer that draws them never
  /// answers a tap meant for the track itself.
  ///
  /// Under a dashed line, pass its [pattern]: a solid edge would fill the
  /// gaps between the dashes.
  static List<Polyline> underlay(
    Iterable<List<LatLng>> stretches, {
    required double strokeWidth,
    bool darkEdge = true,
    StrokePattern pattern = const StrokePattern.solid(),
  }) {
    return [
      for (final points in stretches)
        if (points.isNotEmpty)
          darkEdge
              ? _edge(
                  points,
                  strokeWidth + edgeWidth * 2,
                  MapTrackColors.casing,
                  halo: haloWidth * 2,
                  pattern: pattern,
                )
              : _edge(
                  points,
                  strokeWidth + haloWidth * 2,
                  MapTrackColors.halo,
                  pattern: pattern,
                ),
    ];
  }

  static Polyline _edge(
    List<LatLng> points,
    double width,
    Color color, {
    double halo = 0,
    StrokePattern pattern = const StrokePattern.solid(),
  }) {
    return Polyline(
      points: points,
      color: color,
      strokeWidth: width,
      borderStrokeWidth: halo,
      borderColor: MapTrackColors.halo,
      strokeCap: StrokeCap.round,
      strokeJoin: StrokeJoin.round,
      pattern: pattern,
    );
  }
}
