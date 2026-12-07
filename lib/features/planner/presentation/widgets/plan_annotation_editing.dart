import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_annotation_sheet.dart';

/// Opens the note sheet and applies what it returns to the plan being edited
/// (issue #3533): adds a new note, saves an edited one, or deletes it.
/// A locked plan is never changed; callers do not offer editing there.
Future<void> editPlanAnnotation(
  BuildContext context,
  WidgetRef ref, {
  PlanAnnotation? existing,
  int seconds = 0,
  double depthMeters = 0,
}) async {
  if (ref.read(planLockedProvider)) return;
  final result = await showPlanAnnotationSheet(
    context,
    existing: existing,
    seconds: seconds,
    depthMeters: depthMeters,
    units: ref.read(unitFormatterProvider),
  );
  if (result == null) return;
  final notifier = ref.read(divePlanNotifierProvider.notifier);
  switch (result) {
    case PlanAnnotationSaved(:final annotation):
      if (existing == null) {
        notifier.addAnnotation(annotation);
      } else {
        notifier.updateAnnotation(annotation);
      }
    case PlanAnnotationDeleted():
      if (existing != null) notifier.removeAnnotation(existing.id);
  }
}

/// Where a note added from the list starts: the end of the planned
/// segments, at the last segment's depth, so it lands on the profile.
(int, double) planAnnotationDefaultPoint(DivePlanState state) {
  final segments = state.segments;
  if (segments.isEmpty) return (0, 0);
  final seconds = segments.fold<int>(0, (sum, s) => sum + s.durationSeconds);
  final last = segments.reduce((a, b) => b.order >= a.order ? b : a);
  return (seconds, last.targetDepth);
}
