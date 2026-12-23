import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// What a [LakeMarker] stands for, so the builder can draw it.
enum LakeMarkerKind { site, feature, pathMark, diver }

/// A marker the view places over the scene: a point on the water surface,
/// or [depthMeters] below it.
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
  final double depthMeters;
  final LakeMarkerKind kind;

  /// The site the view is about, among the others.
  final bool highlighted;
}

/// Draws [markers] at their screen [positions] (null = off screen), which
/// change every frame without rebuilding the scene below.
class LakeMarkerLayer extends StatelessWidget {
  const LakeMarkerLayer({
    super.key,
    required this.markers,
    required this.positions,
    required this.builder,
  });

  final List<LakeMarker> markers;
  final ValueListenable<List<Offset?>> positions;
  final Widget Function(BuildContext context, LakeMarker marker) builder;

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

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<Offset?>>(
    valueListenable: positions,
    builder: (context, positions, _) => Stack(
      children: [
        for (var i = 0; i < positions.length; i++)
          if (i < markers.length && positions[i] != null)
            Positioned(
              // By site, not by place in the list: a marker leaving the view
              // must not hand a finger on the next one to another site.
              key: ValueKey('lakeMarker_${markers[i].id}'),
              left: positions[i]!.dx,
              top: positions[i]!.dy,
              child: FractionalTranslation(
                // The marker's bottom centre sits on the spot.
                translation: const Offset(-0.5, -1),
                child: builder(context, markers[i]),
              ),
            ),
      ],
    ),
  );
}
