import 'package:flutter/material.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_key_figures.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_result_status.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The worst-case bailout's stop table with the figures to remember of it,
/// and a switch to the same ascent at GF 100/100 for comparison (issue
/// #5924). The switch is left out when [planned] is at that pair already.
class BailoutScheduleSection extends ConsumerWidget {
  const BailoutScheduleSection({
    super.key,
    required this.planned,
    required this.units,
  });

  final BailoutOutcome planned;
  final UnitFormatter units;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final gf = planned.gradientFactors;
    final comparable = gf != null && gf != comparisonBailoutGf;
    final comparison = comparable ? ref.watch(comparisonBailoutProvider) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.plannerCanvas_bailout_schedule,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.outline,
          ),
        ),
        const SizedBox(height: Spacing.s4),
        if (comparable) ...[
          SegmentedButton<bool>(
            key: const Key('bailoutGfComparison'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: false,
                label: Text(
                  l10n.settings_decompression_gfValue(gf.low, gf.high),
                ),
              ),
              ButtonSegment(
                value: true,
                label: Text(
                  l10n.settings_decompression_gfValue(
                    comparisonBailoutGf.low,
                    comparisonBailoutGf.high,
                  ),
                ),
              ),
            ],
            selected: {comparison != null},
            onSelectionChanged: (selection) =>
                ref.read(showComparisonBailoutProvider.notifier).state =
                    selection.single,
          ),
          const SizedBox(height: Spacing.s4),
        ],
        if (comparison == null)
          _BailoutAscent(outcome: planned, units: units)
        else ...[
          Text(
            l10n.plannerCanvas_bailout_comparisonNote(gf!.low, gf.high),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: Spacing.s4),
          PlanResultSection(
            view: comparison,
            builder: (BailoutOutcome outcome) => _BailoutAscent(
              outcome: outcome,
              units: units,
              // Its worst case can fall on another moment of the dive.
              showFailure:
                  outcome.worstCase.runtimeSeconds !=
                  planned.worstCase.runtimeSeconds,
            ),
          ),
        ],
      ],
    );
  }
}

/// One bailout ascent: its key figures, then its stop table.
class _BailoutAscent extends StatelessWidget {
  const _BailoutAscent({
    required this.outcome,
    required this.units,
    this.showFailure = false,
  });

  final BailoutOutcome outcome;
  final UnitFormatter units;
  final bool showFailure;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = Theme.of(context).textTheme.bodyMedium;
    final unit = units.settings.depthUnit;
    final figures = BailoutKeyFigures.of(outcome, unit: unit);
    String depth(double meters) => units.formatDepth(meters, decimals: 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showFailure)
          Text(
            l10n.plannerCanvas_bailout_worstCase(
              '${bailoutScheduleMinutes(outcome).ascentStart}',
              depth(outcome.worstCase.depthMeters),
            ),
            style: style,
          ),
        Wrap(
          spacing: Spacing.s16,
          runSpacing: Spacing.s4,
          children: [
            Text(switch (figures.firstStopMeters) {
              final stop? => l10n.plannerCanvas_bailout_firstStop(depth(stop)),
              null => l10n.plannerCanvas_bailout_noStop,
            }, style: style),
            if (figures.minutesToShallow case final minutes?)
              Text(
                l10n.plannerCanvas_bailout_timeToDepth(
                  depth(BailoutKeyFigures.shallowMetersIn(unit)),
                  minutes,
                ),
                style: style,
              ),
            Text(
              l10n.plannerCanvas_bailout_timeToSurface(
                figures.minutesToSurface,
              ),
              style: style,
            ),
          ],
        ),
        const SizedBox(height: Spacing.s4),
        BailoutScheduleTable(rows: outcome.worstCaseRows, units: units),
      ],
    );
  }
}

/// The worst-case bailout point's schedule: depth/duration/RT/gas, read the
/// same way as the main decompression table (#3137).
class BailoutScheduleTable extends StatelessWidget {
  const BailoutScheduleTable({
    super.key,
    required this.rows,
    required this.units,
  });

  final List<PlanScheduleRow> rows;
  final UnitFormatter units;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final lines = scheduleLines(rows);
    final headerStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.outline,
    );
    final switchStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w600,
    );

    Widget cell(String text, {TextStyle? style, int flex = 1}) => Expanded(
      flex: flex,
      child: Text(text, style: style ?? theme.textTheme.bodySmall),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const SizedBox(width: 16),
            cell(l10n.plannerCanvas_table_depth, style: headerStyle),
            cell(l10n.plannerCanvas_table_duration, style: headerStyle),
            cell(l10n.plannerCanvas_table_runtime, style: headerStyle),
            cell(l10n.plannerCanvas_table_gas, style: headerStyle, flex: 2),
            cell(l10n.plannerCanvas_table_ppO2, style: headerStyle),
            cell(l10n.plannerCanvas_table_end, style: headerStyle),
          ],
        ),
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                SizedBox(
                  width: 16,
                  child: Text(
                    scheduleRowGlyph(line.row.kind),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                cell(units.formatDepth(line.row.depthMeters, decimals: 0)),
                cell(line.durationLabel('′')),
                cell('${line.runtimeMinutes}′'),
                cell(
                  GasMix(
                    o2: line.row.gasFO2 * 100,
                    he: line.row.gasFHe * 100,
                  ).localizedName(l10n),
                  style: line.row.gasSwitch ? switchStyle : null,
                  flex: 2,
                ),
                // A CCR setpoint change stands out like a gas switch (#5923).
                cell(
                  line.row.ppO2.toStringAsFixed(2),
                  style: line.row.setpointChange ? switchStyle : null,
                ),
                cell(units.formatDepth(line.row.endMeters, decimals: 0)),
              ],
            ),
          ),
      ],
    );
  }
}
