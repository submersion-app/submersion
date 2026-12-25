import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_headline_figures.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_sheet.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_summary.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_source_dive_compare_strip.dart';

/// The always-visible results column of Mission Control: a compact summary
/// over the full results content.
class PlanResultsPane extends ConsumerWidget {
  const PlanResultsPane({
    super.key,
    required this.controller,
    this.shrinkWrap = false,
  });

  final ScrollController controller;

  /// When true, the results sheet lays out to its natural height instead of
  /// scrolling on its own, so it can sit inside an outer scrollable (the
  /// phone tab deck) rather than fighting it for scroll gestures.
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outcome = ref.watch(activePlanOutcomeProvider);
    final figures = ref.watch(planHeadlineFiguresProvider);

    final summary = Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: PlanResultsSummary(outcome: outcome, figures: figures),
    );

    if (shrinkWrap) {
      return Column(
        children: [
          summary,
          const PlanSourceDiveCompareStrip(),
          PlanResultsSheet(controller: controller, shrinkWrap: true),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          // Large text stacks the summary's figures in rows, and a plan made
          // from a logged dive adds a row for each of its cylinders. Together
          // they scroll past half the pane, so the results keep the rest.
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight / 2),
            child: SingleChildScrollView(
              primary: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [summary, const PlanSourceDiveCompareStrip()],
              ),
            ),
          ),
          Expanded(child: PlanResultsSheet(controller: controller)),
        ],
      ),
    );
  }
}
