import 'dart:math' as math;
import 'dart:ui';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_metric_colors.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Whether the planner's chart draws the deco zone: the dive log's switch.
///
/// That switch lives in the dive log's chart state, which a chart preset
/// loaded for a dive can set (issue #5504). The planner follows it only
/// while Default is in effect, as it always has; while a named preset is, or
/// one is being chosen, it keeps to Default's stored value, so opening a
/// dive never switches the planner's deco zone on or off.
final planChartShowsDecoZoneProvider = Provider.autoDispose<bool>((ref) {
  final onChart = ref.watch(
    profileLegendProvider.select(
      (legend) =>
          legend.presetId == kDefaultChartPresetId && !legend.presetPending
          ? legend.showDecoZone
          : null,
    ),
  );
  return onChart ??
      ref.watch(
        defaultChartPresetValuesProvider.select(
          (values) => values[ChartPresetSwitch.decoZone],
        ),
      );
});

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
      final show = ref.watch(planChartShowsDecoZoneProvider);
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
