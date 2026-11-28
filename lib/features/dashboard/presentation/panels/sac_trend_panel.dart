import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/home_trend_rules.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_charts.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The diver's gas consumption over their last 30 dives that have one, in
/// the lane they read (SAC in bar a minute, or RMV in litres a minute).
class SacTrendPanel extends ConsumerWidget {
  const SacTrendPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final sac = ref.watch(homeSacLaneProvider) == GasConsumptionLane.sac;
    final series = ref.watch(homeSacSeriesProvider);
    final points = series.value ?? const <TrendDataPoint>[];
    final shown = [
      for (final p in points)
        sac ? units.convertSac(p.value) : units.convertRmv(p.value),
    ];
    // Spoken with its unit, at the unit's own precision.
    final latest = points.isEmpty
        ? null
        : sac
        ? units.formatSac(points.last.value)
        : units.formatRmv(points.last.value);
    return HomePanel(
      icon: Icons.air,
      accentKey: HomeAccentKeys.insights,
      title: sac
          ? l10n.dashboard_panel_sacTrend
          : l10n.dashboard_panel_rmvTrend,
      trailing: points.isEmpty ? null : _header(context, units, sac, shown),
      semanticsValue: latest ?? '',
      onTap: () => context.push('/insights'),
      child: HomePanelAsync<List<TrendDataPoint>>(
        value: series,
        isEmpty: (p) => p.isEmpty,
        emptyText: l10n.dashboard_panel_noSac,
        emptyIcon: Icons.air,
        builder: (_) => HomeSparkline(shown, fill: true),
      ),
    );
  }

  /// "avg 15.2 L/min", plus the change from the first half of the dives
  /// shown to the second when each half has enough dives to compare.
  String _header(
    BuildContext context,
    UnitFormatter units,
    bool sac,
    List<double> shown,
  ) {
    final l10n = context.l10n;
    final decimals = sac ? units.sacDecimals : units.rmvDecimals;
    final unit = sac ? units.sacSymbol : units.rmvSymbol;
    final mean = shown.reduce((a, b) => a + b) / shown.length;
    final average = l10n.dashboard_panel_avgValue(
      '${formatFixedForDisplay(mean, decimals)} $unit',
    );
    final change = homeHalvesChange(shown);
    if (change == null) return average;
    // Rounded before the sign is chosen, so a change too small to show
    // reads 0 rather than +0 or -0.
    final scale = math.pow(10, decimals);
    final rounded = (change * scale).round() / scale;
    // A change too small to show says nothing, as the other comparisons
    // leave theirs out.
    if (rounded == 0) return average;
    final sign = rounded > 0 ? '+' : '';
    return '$average · $sign${formatFixedForDisplay(rounded, decimals)}';
  }
}
