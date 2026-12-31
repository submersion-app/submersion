import 'dart:math' as math;

import 'package:submersion/features/dive_log/domain/services/bottom_time_calculator.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';

/// When a plan's final ascent starts, in seconds: the end of the last leg
/// that holds or goes down at bottom depth (issue #5275). A shallower leg is
/// a stop the diver entered by hand, part of the ascent. Null without legs.
int? planAscentStartSeconds(List<ResolvedLeg> legs) {
  final maxDepth = legs.fold<double>(
    0,
    (deepest, leg) => math.max(deepest, leg.endDepth),
  );
  final threshold = BottomTimeCalculator.ascentThresholdMeters(maxDepth);
  int? start;
  for (final leg in legs) {
    if (leg.endDepth >= leg.startDepth && leg.endDepth >= threshold) {
      start = leg.runtimeSeconds;
    }
  }
  return start;
}
