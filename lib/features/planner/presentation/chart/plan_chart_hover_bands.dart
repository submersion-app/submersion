import 'package:flutter/material.dart';

import 'package:submersion/features/planner/presentation/chart/plan_chart_geometry.dart';
import 'package:submersion/features/planner/presentation/providers/plan_hover.dart';

/// The bands the profile shades for the stretches of run time another view
/// of the plan points at (#5540), each as tall as the plot. [ranges] are the
/// shaded stretches (see `planShadedRange`); a stretch outside the plot, or
/// of no width on it, draws nothing. For a [Stack] over the chart.
List<Widget> planChartHoverBands({
  required PlanChartGeometry geometry,
  required List<PlanHoverRange>? ranges,
  required Color fill,
}) {
  final plot = geometry.plotRect;
  double xAt(int seconds) =>
      geometry.xFor(seconds.toDouble()).clamp(plot.left, plot.right).toDouble();
  final bands = [
    for (final r in ranges ?? const <PlanHoverRange>[])
      if (xAt(r.end) > xAt(r.start)) (left: xAt(r.start), right: xAt(r.end)),
  ];
  return [
    for (final (i, band) in bands.indexed)
      Positioned(
        key: i == 0
            ? const Key('planChartHoverBand')
            : ValueKey('planChartHoverBand-$i'),
        left: band.left,
        top: plot.top,
        width: band.right - band.left,
        height: plot.height,
        child: IgnorePointer(
          child: DecoratedBox(decoration: BoxDecoration(color: fill)),
        ),
      ),
  ];
}
