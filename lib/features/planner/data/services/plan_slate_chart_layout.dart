/// Where the slate's depth chart puts its labels, apart from the drawing, so
/// the placement can be tested without rendering a PDF. All lengths are in
/// points, measured down from the top of the chart.
library;

import 'dart:math' as math;

/// The room a stop label takes in the chart's stop type: at least that of
/// "42m · 12'", and more where the stop also names its air break.
double planSlateLabelWidth(String label) => math.max(42, label.length * 4.2);

/// The closest two lines of chart labels can stand without touching.
const planSlateLabelHeight = 10.0;

/// The furthest a stop label may move from its stop to clear another one.
/// Past this it reads as belonging to a different depth.
const _maxLabelShift = 2 * planSlateLabelHeight;

/// The step between depth labels for a plot reaching [maxDepth], in the
/// unit the labels print in.
///
/// Up to about 60 m these are the steps of the chart on screen. The slate's
/// plot is far shorter than that chart, so a deeper dive, or one in feet,
/// takes a wider step that keeps its labels apart.
double planSlateDepthStep(double maxDepth, {required double plotHeight}) {
  final usual = planSlateNiceInterval(maxDepth);
  const wider = [50.0, 100.0, 200.0, 500.0];
  return [usual, ...wider].firstWhere(
    (step) => step * plotHeight >= planSlateLabelHeight * maxDepth,
    orElse: () => wider.last,
  );
}

/// The step the planner's chart on screen marks an axis of [maxValue] with.
double planSlateNiceInterval(double maxValue) {
  if (maxValue <= 0) return 5;
  if (maxValue <= 10) return 2;
  if (maxValue <= 20) return 5;
  if (maxValue <= 50) return 10;
  if (maxValue <= 100) return 20;
  return 30;
}

/// A stop label and the place of its top left corner.
typedef PlanSlateLabelSpot = ({String label, double x, double y});

/// Places [wanted], in dive order, inside a plot running from [top] to
/// [bottom].
///
/// A label that would print on one already placed moves down until it is
/// clear. One that finds no room near its own stop is left out: the schedule
/// table lists every stop, and an unreadable label helps nobody.
List<PlanSlateLabelSpot> placePlanSlateStopLabels(
  Iterable<PlanSlateLabelSpot> wanted, {
  required double top,
  required double bottom,
}) {
  final lowest = bottom - planSlateLabelHeight;
  final placed = <PlanSlateLabelSpot>[];
  for (final (:label, :x, :y) in wanted) {
    final right = x + planSlateLabelWidth(label);
    final start = y.clamp(top, lowest).toDouble();
    // From the highest down, so one pass clears every label in the way.
    final neighbours =
        placed
            .where((s) => s.x < right && x < s.x + planSlateLabelWidth(s.label))
            .toList()
          ..sort((a, b) => a.y.compareTo(b.y));
    var spot = start;
    for (final other in neighbours) {
      if ((spot - other.y).abs() < planSlateLabelHeight) {
        spot = other.y + planSlateLabelHeight;
      }
    }
    if (spot > lowest || spot - start > _maxLabelShift) continue;
    placed.add((label: label, x: x, y: spot));
  }
  return placed;
}
