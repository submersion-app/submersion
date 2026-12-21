import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/features/planner/presentation/chart/plan_rmv_legend.dart';

/// Distraction-free chart view for phones (and anyone who wants it):
/// pushed from the chart's expand button.
class PlanChartFullscreenPage extends StatelessWidget {
  const PlanChartFullscreenPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: const Padding(
        padding: EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: PlanProfileChart()),
            // What the bailout line's colours mean; nothing outside Bailout.
            Padding(
              padding: EdgeInsets.fromLTRB(
                Spacing.s8,
                Spacing.s4,
                Spacing.s8,
                0,
              ),
              child: PlanRmvLegend(),
            ),
          ],
        ),
      ),
    );
  }
}
