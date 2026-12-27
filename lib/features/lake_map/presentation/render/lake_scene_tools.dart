import 'package:flutter/foundation.dart';

import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_heading.dart';

/// Asks a lake view to turn its camera to the north.
class LakeNorthRequests extends ChangeNotifier {
  void turnNorth() => notifyListeners();
}

/// What a lake view and the controls around it tell each other for the depth
/// read-out and the compass (issue #6220). The host owns it, so a tapped spot
/// outlives a view that starts over.
class LakeSceneTools {
  /// The way the camera looks; null before it stands.
  final ValueNotifier<LakeHeading?> heading = ValueNotifier(null);

  final LakeNorthRequests north = LakeNorthRequests();

  /// The spot of the terrain the diver tapped.
  final ValueNotifier<LakeSpot?> spot = ValueNotifier(null);

  void dispose() {
    heading.dispose();
    north.dispose();
    spot.dispose();
  }
}
