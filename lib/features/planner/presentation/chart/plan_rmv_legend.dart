import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_palette.dart';
import 'package:submersion/features/planner/presentation/chart/plan_scrub_readout.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The legend dot's diameter: a mark beside a label, not a spacing value.
const double _dotSize = 8;

/// The key every legend dot carries, for tests.
const planRmvLegendDotKey = Key('planRmvLegendDot');

/// What the coloured stretches of the bailout profile line mean (issue
/// #5965): one entry per breathing-rate phase, in the order they run, with
/// the rate it is charged at. Renders nothing when the chart shows no phases,
/// so it only appears in the Bailout view of a rebreather plan.
///
/// A phase whose rate changes part-way (a problem-solving hold that outlasts
/// the hypercapnia phase) is listed once per rate, as the line colours it the
/// same throughout but the readout names two rates.
class PlanRmvLegend extends ConsumerWidget {
  const PlanRmvLegend({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bands = ref.watch(
      planCanvasSeriesProvider.select((series) => series.rmvBands),
    );
    final entries = <({BailoutRmvPhaseKind kind, double amv})>[];
    for (final band in bands) {
      if (band.endSeconds <= band.startSeconds) continue;
      final entry = (kind: band.kind, amv: band.amv);
      if (!entries.contains(entry)) entries.add(entry);
    }
    if (entries.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final palette = PlanChartPalette.of(theme);
    final units = ref.watch(unitFormatterProvider);
    final l10n = context.l10n;
    final style = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Wrap(
      spacing: Spacing.s12,
      runSpacing: Spacing.s4,
      children: [
        for (final entry in entries)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: _dotSize,
                child: DecoratedBox(
                  key: planRmvLegendDotKey,
                  decoration: BoxDecoration(
                    color: palette.rmvColor(entry.kind),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: Spacing.s4),
              // A long name in a narrow column breaks rather than overflows.
              Flexible(
                child: Text(
                  l10n.plannerCanvas_scrub_rmv(
                    rmvPhaseName(l10n, entry.kind),
                    units.formatRmv(entry.amv),
                  ),
                  style: style,
                ),
              ),
            ],
          ),
      ],
    );
  }
}
