import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/presentation/chart/plan_annotation_layer.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_geometry.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_annotation_editing.dart';

/// The chart's handling of plan notes (issue #3533): a right-click or a
/// long-press on the profile adds a note there, and one on a note, or a tap
/// on it, opens it. A locked plan shows its notes and takes none of this.
mixin PlanChartAnnotationGestures on ConsumerState<PlanProfileChart> {
  /// The note a press began on; a tap on it opens it.
  int? notePress;

  bool get notesEditable => !ref.read(planLockedProvider);

  /// Opens the note at [local], or a new one there. Time snaps to a tenth of
  /// a minute and depth to a whole unit, as the editor shows them.
  void openNoteAt(
    PlanChartGeometry geometry,
    List<PlacedPlanAnnotation> placed,
    Offset local,
  ) {
    if (!notesEditable) return;
    final hit = hitTestPlanAnnotation(placed, local);
    if (hit != null) {
      openNote(placed[hit]);
      return;
    }
    final units = ref.read(unitFormatterProvider);
    final seconds = (math.max(0, geometry.timeAtDx(local.dx)) / 6).round() * 6;
    final depth = units.convertDepth(math.max(0, geometry.depthAtDy(local.dy)));
    editPlanAnnotation(
      context,
      ref,
      seconds: seconds,
      depthMeters: units.depthToMeters(depth.roundToDouble()),
    );
  }

  void openNote(PlacedPlanAnnotation placed) {
    if (!notesEditable) return;
    editPlanAnnotation(context, ref, existing: placed.annotation);
  }
}
