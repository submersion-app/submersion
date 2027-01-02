import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/presentation/open_chart_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';

export 'package:submersion/features/insights/presentation/open_chart_dives.dart'
    show ChartDiveIdsLoader;

/// Opens the dive list on the dives behind [row], a number on the Insights
/// map. As [openChartDives], under the map's own filter: the list holds the
/// dives the mark counted, the time range included.
Future<void> openMapDives(
  BuildContext context,
  WidgetRef ref, {
  required String chart,
  required String row,
  required ChartDiveIdsLoader load,
}) => openChartDives(
  context,
  ref,
  chart: chart,
  row: row,
  scope: ref.read(insightsMapFilterProvider),
  load: load,
);
