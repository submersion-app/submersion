import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_3d/domain/viewport_drag.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';

/// The diver's drag directions for the seascapes, from the switches the lake
/// map uses too (issue #6207).
///
/// The two renderers name the same feel differently: the lake camera looks
/// around, so its content follows the finger with "reverse" on, which is its
/// default; the seascape turns the scene itself and follows the finger as it
/// is. So a switch at its default leaves both views as they always were, and
/// changing it turns both the other way.
final terrainDragProvider = Provider<ViewportDrag>((ref) {
  final controls = ref.watch(lakeMapControlsNotifierProvider);
  return ViewportDrag(
    reverseX: !controls.invertX,
    reverseY: !controls.invertY,
    reversePan: controls.invertGrab,
  );
});
