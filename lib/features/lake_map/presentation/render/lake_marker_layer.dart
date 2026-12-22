import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// A marker the view places over the scene: a point on the water surface.
class LakeMarker {
  const LakeMarker({
    required this.id,
    required this.label,
    required this.longitude,
    required this.latitude,
  });

  final String id;
  final String label;
  final double longitude;
  final double latitude;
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

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<Offset?>>(
    valueListenable: positions,
    builder: (context, positions, _) => Stack(
      children: [
        for (var i = 0; i < positions.length; i++)
          if (i < markers.length && positions[i] != null)
            Positioned(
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
