import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// What a [LakeMarker] stands for, so the builder can draw it.
/// [pathMarker] is one the recording device set along a route.
enum LakeMarkerKind { site, feature, pathMarker, diver }

/// A marker the view places over the scene: a point on the water surface,
/// [depthMeters] below it, or on the lake bed.
class LakeMarker {
  const LakeMarker({
    required this.id,
    required this.label,
    required this.longitude,
    required this.latitude,
    this.depthMeters = 0,
    this.kind = LakeMarkerKind.site,
    this.highlighted = false,
  });

  final String id;
  final String label;
  final double longitude;
  final double latitude;

  /// Null where nobody recorded it: the marker then stands on the lake bed
  /// rather than at an invented depth.
  final double? depthMeters;
  final LakeMarkerKind kind;

  /// The site the view is about, among the others.
  final bool highlighted;
}

typedef LakeMarkerBuilder =
    Widget Function(BuildContext context, LakeMarker marker);

/// Where [markers] are in the lake's local frame, worked out once and
/// projected to the screen every frame.
class LakeMarkerPlacement {
  LakeMarkerPlacement(
    List<LakeMarker> markers, {
    required LocalFrame frame,
    required double exaggeration,
  }) : _spots = [for (final m in markers) _spotOf(m, frame, exaggeration)];

  final List<({double x, double z, double? y})> _spots;

  bool get isEmpty => _spots.isEmpty;

  static ({double x, double z, double? y}) _spotOf(
    LakeMarker marker,
    LocalFrame frame,
    double exaggeration,
  ) {
    final (x, z) = frame.toLocal(marker.longitude, marker.latitude);
    final depth = marker.depthMeters;
    return (x: x, z: z, y: depth == null ? null : -depth * exaggeration);
  }

  /// The screen position of every marker, null for one behind the camera.
  /// One without a depth stands on the terrain [groundAt] finds under it,
  /// and on the surface where that is land or not loaded.
  List<Offset?> project(
    Offset? Function(vm.Vector3 point) toScreen, {
    required double? Function(double x, double z) groundAt,
  }) => [
    for (final s in _spots)
      toScreen(
        vm.Vector3(s.x, s.y ?? math.min(0, groundAt(s.x, s.z) ?? 0), s.z),
      ),
  ];
}

/// Draws [markers] at their screen [positions] (null = off screen), which
/// change every frame without rebuilding the scene below.
///
/// Belongs over the scene inside the camera's input, not beside it: a drag,
/// a pinch or a wheel turn that starts on a marker still moves the view, and
/// a tap opens the marker.
class LakeMarkerLayer extends StatelessWidget {
  const LakeMarkerLayer({
    super.key,
    required this.markers,
    required this.positions,
    required this.builder,
    this.onFeatureTap,
  });

  final List<LakeMarker> markers;
  final ValueListenable<List<Offset?>> positions;
  final LakeMarkerBuilder builder;

  /// Opens the feature nearest to a tap within [touchRadius] of its glyph,
  /// as in the seascape: the glyph alone is too small for a finger.
  final ValueChanged<LakeMarker>? onFeatureTap;

  static const double touchRadius = 24;

  /// The icon size of a feature's glyph, and how far the middle of the
  /// glyph (its icon in a ring of 2) is above the spot it stands on.
  static const double featureIconSize = 16;
  static const double _featureRise = featureIconSize / 2 + 2;

  /// How far outside the view a spot may lie while its marker still reaches
  /// into it: half a label sideways, a pin with a large-text label above it.
  static const double _reach = 100;

  /// The [positions] of [spots], screen points of the markers (null behind
  /// the eye): none for a spot whose marker is off the [view], so a lake
  /// full of sites builds only the ones on screen.
  static List<Offset?> onScreen(Iterable<Offset?> spots, Size view) {
    final area = (Offset.zero & view).inflate(_reach);
    return [
      for (final spot in spots)
        spot != null && area.contains(spot) ? spot : null,
    ];
  }

  /// The marker whose glyph or name is at [point], the nearest of several.
  static LakeMarker? markerAt(
    Offset point,
    List<LakeMarker> markers,
    List<Offset?> positions,
  ) {
    LakeMarker? nearest;
    var best = double.infinity;
    for (var i = 0; i < markers.length && i < positions.length; i++) {
      final spot = positions[i];
      if (spot == null) continue;
      final d = point - spot;
      if (!_covers(markers[i], d)) continue;
      if (d.distance >= best) continue;
      best = d.distance;
      nearest = markers[i];
    }
    return nearest;
  }

  /// Whether a finger [d] away from the spot of [marker] touches it: the dot
  /// on the spot, the glyph above it, or a site's pin and the name over that.
  static bool _covers(LakeMarker marker, Offset d) => switch (marker.kind) {
    LakeMarkerKind.pathMarker || LakeMarkerKind.diver => d.distance <= _tapDot,
    LakeMarkerKind.feature =>
      d.translate(0, _featureRise).distance <= touchRadius,
    LakeMarkerKind.site =>
      d.dy >= -_tapRise &&
          d.dy <= _tapDrop &&
          d.dx.abs() <= (d.dy < -_pinRise ? _nameReach(marker) : _tapPin),
  };

  /// About half as wide as the name is drawn, at most what it is cut to.
  static double _nameReach(LakeMarker marker) =>
      (marker.label.length * _letter / 2 + Spacing.s6).clamp(_tapPin, 80);

  static const double _letter = 7;
  static const double _tapDot = 16;
  static const double _tapPin = 24;
  static const double _pinRise = 24;
  static const double _tapRise = 44;
  static const double _tapDrop = 12;

  LakeMarker? _featureNear(Offset point) {
    final at = positions.value;
    LakeMarker? nearest;
    var best = touchRadius;
    for (var i = 0; i < markers.length && i < at.length; i++) {
      final spot = at[i];
      if (spot == null || markers[i].kind != LakeMarkerKind.feature) continue;
      final distance = (spot.translate(0, -_featureRise) - point).distance;
      if (distance <= best) {
        best = distance;
        nearest = markers[i];
      }
    }
    return nearest;
  }

  @override
  Widget build(BuildContext context) {
    final openFeature = onFeatureTap;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Under the markers, so a tap right on one still goes to it. Takes
        // part only near a feature: a second recognizer everywhere would
        // make each drag of the camera wait until it is no tap.
        if (openFeature != null)
          GestureDetector(
            // Each glyph is a button of its own for assistive technology.
            excludeFromSemantics: true,
            onTapUp: (details) {
              final feature = _featureNear(details.localPosition);
              if (feature != null) openFeature(feature);
            },
            child: CustomPaint(
              painter: _TouchAreas((point) => _featureNear(point) != null),
            ),
          ),
        ValueListenableBuilder<List<Offset?>>(
          valueListenable: positions,
          builder: (context, positions, _) => Stack(
            children: [
              for (var i = 0; i < positions.length; i++)
                if (i < markers.length)
                  if (positions[i] case final spot?)
                    Positioned(
                      // By marker, not by place in the list: one leaving the
                      // view must not hand a finger on the next one to
                      // another site.
                      key: ValueKey(
                        'lakeMarker_${markers[i].kind.name}_${markers[i].id}',
                      ),
                      left: spot.dx,
                      top: spot.dy,
                      child: FractionalTranslation(
                        // The marker's bottom centre sits on the spot.
                        translation: const Offset(-0.5, -1),
                        child: builder(context, markers[i]),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Paints nothing; it only says where a touch counts.
class _TouchAreas extends CustomPainter {
  const _TouchAreas(this.covers);

  final bool Function(Offset point) covers;

  @override
  void paint(Canvas canvas, Size size) {}

  @override
  bool? hitTest(Offset position) => covers(position);

  @override
  bool shouldRepaint(_TouchAreas oldDelegate) => false;
}
