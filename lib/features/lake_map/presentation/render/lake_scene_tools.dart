import 'package:flutter/foundation.dart';

import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_measure_line.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_heading.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_spot_tracker.dart';

/// Asks a lake view to turn its camera to the north.
class LakeNorthRequests extends ChangeNotifier {
  void turnNorth() => notifyListeners();
}

/// What a lake view and the controls around it tell each other for the depth
/// read-out and the compass (issue #6220) and for measuring (issue #6221).
/// The host owns it, so a tapped spot and a measurement outlive a view that
/// starts over.
class LakeSceneTools {
  /// The way the camera looks; null before it stands.
  final ValueNotifier<LakeHeading?> heading = ValueNotifier(null);

  final LakeNorthRequests north = LakeNorthRequests();

  /// The spot of the terrain the diver tapped.
  final ValueNotifier<LakeSpot?> spot = ValueNotifier(null);

  /// How [spot] was last read; kept by the view.
  final LakeSpotReading spotReading = LakeSpotReading();

  /// The measurement under way; null while a tap shows the depth instead.
  final ValueNotifier<LakeMeasure?> measure = ValueNotifier(null);

  /// [measure] laid over the terrain with the heights read so far; kept by
  /// the view.
  LakeMeasureLine? line;

  /// The terrain along [measure], read by the view.
  final ValueNotifier<LakeProfile> profile = ValueNotifier(LakeProfile.empty);

  /// The distance along [measure] looked up in the cross-section, metres.
  final ValueNotifier<double?> cursor = ValueNotifier(null);

  /// Starts measuring at the tapped [from].
  void startMeasuring(LakeSpot from) {
    spot.value = null;
    measure.value = LakeMeasure([from]);
  }

  /// Changes the measurement, if one is under way.
  void editMeasure(LakeMeasure Function(LakeMeasure measure) edit) {
    final current = measure.value;
    if (current == null) return;
    // A distance along the old line means another spot on the new one.
    cursor.value = null;
    measure.value = edit(current);
  }

  void stopMeasuring() {
    cursor.value = null;
    measure.value = null;
  }

  void dispose() {
    heading.dispose();
    north.dispose();
    spot.dispose();
    measure.dispose();
    profile.dispose();
    cursor.dispose();
  }
}
