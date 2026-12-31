import 'package:submersion/features/universal_import/data/services/missing_tank_pressure_filler.dart';
import 'package:submersion/features/universal_import/data/services/surfacing_pressure_normalizer.dart';
import 'package:submersion/features/universal_import/data/services/tank_pressure_glitch_normalizer.dart';

/// [dive] with its cylinder start and end pressures as a file import writes
/// them: each signal dropout or lead-in reading replaced (issue #2441),
/// whatever the diver's settings, and then, with [trimAtSurfacing] on (the
/// "Tank pressure at surfacing" setting), each end pressure read at the
/// moment the diver surfaced rather than from the post-surfacing tail (issue
/// #1092). The surfacing rule sees the deglitched values. A pressure the
/// source left out is then read from the cylinder's own readings (issue
/// #6188).
///
/// The import and a resync from the original file both call this, so a
/// resync always applies the clean-up the import did (issue #5519). The map
/// is rebuilt where anything changes, never mutated.
Map<String, dynamic> importedDiveTankPressures(
  Map<String, dynamic> dive, {
  required bool trimAtSurfacing,
}) {
  final deglitched = deglitchDiveTankPressures(dive);
  final trimmed = trimAtSurfacing
      ? trimDiveTankPressuresAtSurfacing(deglitched)
      : deglitched;
  return fillMissingTankPressures(trimmed, trimAtSurfacing: trimAtSurfacing);
}
