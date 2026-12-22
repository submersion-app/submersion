import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_charts.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/depth_pie_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Dives per depth band across the whole log, with empty deep bands
/// trimmed. Band edges convert to the diver's unit, as Insights shows them.
class DepthMixPanel extends ConsumerWidget {
  const DepthMixPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final stats = ref.watch(diveStatisticsProvider);
    // The bars are the panel's only numbers, so a screen reader hears each
    // band with its count.
    final bands = trimmedDepthBands(
      stats.value?.depthDistribution ?? const <DepthRangeStat>[],
    );
    // The band with the most dives, the shallower on a tie.
    DepthRangeStat? most;
    for (final b in bands) {
      if (b.count > 0 && (most == null || b.count > most.count)) most = b;
    }
    return HomePanel(
      icon: Icons.stacked_bar_chart,
      accentKey: HomeAccentKeys.insights,
      title: l10n.dashboard_panel_depthMix,
      trailing: most == null
          ? null
          : l10n.dashboard_panel_depthMost(depthBucketLabel(most, units, l10n)),
      semanticsValue: [
        for (final b in bands)
          '${depthBucketLabel(b, units, l10n)}: ${b.count}',
      ].join(', '),
      onTap: () => context.push('/insights'),
      child: HomePanelAsync<DiveStatistics>(
        value: stats,
        isEmpty: (s) => s.depthDistribution.every((b) => b.count == 0),
        emptyText: l10n.dashboard_panel_noDives,
        emptyIcon: Icons.stacked_bar_chart,
        builder: (s) {
          final bands = trimmedDepthBands(s.depthDistribution);
          // Trimming only drops bands from the deep end, so each keeps its
          // index.
          final brightness = Theme.of(context).brightness;
          return HomeBars(
            [for (final b in bands) b.count.toDouble()],
            // The edges between the bands rather than each band's range: a
            // deep log's narrow bars have no room for "100-110m" (issue
            // #5817).
            edgeLabels: depthBandEdgeLabels(bands, units),
            edgeUnit: units.depthSymbol,
            valueLabels: [for (final b in bands) '${b.count}'],
            colors: [
              for (var i = 0; i < bands.length; i++)
                depthBandColor(i, brightness, bands: bands.length),
            ],
          );
        },
      ),
    );
  }
}

/// Where the depth ramp starts on a light theme: its mid shades, the first
/// whose lightest bar stands at about 3:1 against a light panel. The light
/// shades before it are made for a dark page and all but vanish on a light
/// one.
const int _lightThemeRampStart = 5;

/// Band [index] of [bands]' colour, shallow to deep, from the Insights depth
/// chart's palette: from its lightest on a dark theme, as Insights draws it,
/// and from its mid shades on a light one. A log deep enough to need more
/// colours than the mid shades leave starts the light ramp only as far in
/// as it has room for, so every band keeps a colour of its own.
Color depthBandColor(int index, Brightness brightness, {required int bands}) {
  final room = math.max(0, depthBucketColors.length - bands);
  final start = brightness == Brightness.light
      ? math.min(_lightThemeRampStart, room)
      : 0;
  final at = start + index;
  return depthBucketColors[at < depthBucketColors.length
      ? at
      : depthBucketColors.length - 1];
}

/// The bands up to the deepest one with dives: the empty bands past it say
/// nothing and would squeeze the rest.
List<DepthRangeStat> trimmedDepthBands(List<DepthRangeStat> bands) {
  var last = bands.length - 1;
  while (last >= 0 && bands[last].count == 0) {
    last--;
  }
  return bands.sublist(0, last + 1);
}

/// The depth at each edge of [bands], shallow to deep, in the diver's unit:
/// one more than there are bands. The far edge of an open-ended band
/// ("140m+") has no depth and is empty.
List<String> depthBandEdgeLabels(
  List<DepthRangeStat> bands,
  UnitFormatter units,
) {
  String depth(int meters) =>
      '${units.convertDepth(meters.toDouble()).round()}';
  return [
    for (final b in bands) depth(b.minDepth),
    if (bands.isNotEmpty)
      bands.last.openEnded ? '' : depth(bands.last.maxDepth),
  ];
}
