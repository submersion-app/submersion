import 'dart:math' as math;

import 'package:submersion/features/dive_3d/domain/geometry/nice_step.dart';
import 'package:submersion/features/dive_3d/domain/spatial/contour_builder.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';

/// The depth the map's colour ramp ends at when the diver has set no ramp
/// range of their own (issue #5356).
const double kMapDepthScaleDefaultMeters = 60;

/// One colour scale for every depth square on a map, so the same depth gets
/// the same colour on both sides of a seam. Deeper water takes the darkest
/// colour.
double mapDepthScaleMeters(SeascapeAppearance appearance) =>
    appearance.rampMaxDepthMeters ?? kMapDepthScaleDefaultMeters;

/// The contour levels one map square draws.
///
/// Auto mode picks its step from the map's fixed scale, never from the
/// square's own deepest point, so neighbouring squares draw the same lines
/// and they meet at the seam. The lines then continue at that step down to
/// the square's deepest point, so a wall past the scale keeps its lines.
/// Deeper than [_abyssScales] times the scale, past any diveable depth,
/// only every [_abyssEvery]th line is drawn: a wall to thousands of metres
/// would otherwise pack hundreds of lines into one white band. The rule
/// depends on depth alone, so neighbouring squares still agree.
/// Custom mode is the diver's own list, as the seascape uses it.
List<ResolvedContourLevel> mapContourLevels({
  required double scaleMaxMeters,
  required double gridMaxDepthMeters,
  required double displayUnitInMeters,
  required String depthSymbol,
  required SeascapeAppearance appearance,
}) {
  if (appearance.contourMode == SeascapeContourMode.custom &&
      appearance.customLevels.isNotEmpty) {
    return resolvedContourLevels(
      maxDepthMeters: gridMaxDepthMeters,
      displayUnitInMeters: displayUnitInMeters,
      depthSymbol: depthSymbol,
      appearance: appearance,
    );
  }
  if (scaleMaxMeters <= 0 ||
      gridMaxDepthMeters <= 0 ||
      displayUnitInMeters <= 0) {
    return const [];
  }
  // The same rule as the seascape's auto levels (at most 15 over the span,
  // never finer than one display unit), applied to the fixed scale.
  final step = math.max(
    niceStep(scaleMaxMeters / displayUnitInMeters / 15),
    1.0,
  );
  final count = (gridMaxDepthMeters / displayUnitInMeters / step + 1e-9)
      .floor();
  final abyssMeters = scaleMaxMeters * _abyssScales;
  return [
    for (var k = 1; k <= count; k++)
      if (k * step * displayUnitInMeters <= abyssMeters + 1e-9 ||
          k % _abyssEvery == 0)
        ResolvedContourLevel(
          depthMeters: k * step * displayUnitInMeters,
          isMajor: k % 5 == 0,
          label: formatContourLevel(k * step, depthSymbol),
        ),
  ];
}

/// How many times the scale's depth the map draws every contour line to.
const double _abyssScales = 5;

/// Deeper than that, the map draws one line in this many.
const int _abyssEvery = 25;
