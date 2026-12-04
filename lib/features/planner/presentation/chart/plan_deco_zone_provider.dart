import 'dart:math' as math;
import 'dart:ui';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_metric_colors.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The deco zone the planner's chart draws (issue #5275), in the diver's own
/// colour: the previewed dive's when one is shown, as with the ceiling. The
/// line is empty while its switch, the dive log's, is off.
final planChartDecoZoneProvider =
    Provider.autoDispose<
      ({List<CanvasPoint> line, CanvasPoint? entry, Color color})
    >((ref) {
      final argb = ref.watch(
        settingsProvider.select(
          (s) => s.profileMetricColors.effectiveArgb(ProfileMetric.decoZone),
        ),
      );
      final color = argb == null ? ProfileMetricColors.decoZone : Color(argb);
      final show = ref.watch(
        profileLegendProvider.select((legend) => legend.showDecoZone),
      );
      if (!show) return (line: const [], entry: null, color: color);
      final ghost = ref.watch(contingencyGhostSeriesProvider);
      final PlanCanvasSeries shown =
          ghost ?? ref.watch(planCanvasSeriesProvider);
      return (line: shown.decoZone, entry: shown.decoZoneEntry, color: color);
    });

/// How far the chart's axes reach to cover every one of [drawn].
({double maxTime, double maxDepth}) planChartExtent(
  Iterable<PlanCanvasSeries?> drawn,
) {
  var maxTime = 0.0;
  var maxDepth = 0.0;
  for (final series in drawn) {
    if (series == null) continue;
    maxTime = math.max(maxTime, series.maxTimeSeconds);
    maxDepth = math.max(maxDepth, series.maxDepth);
  }
  return (maxTime: maxTime, maxDepth: maxDepth);
}
