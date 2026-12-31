import 'package:flutter/material.dart';

import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_lab/domain/entities/branch_state.dart';
import 'package:submersion/features/dive_lab/domain/entities/compare_column.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_consumption.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_delta.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_outcome.dart';
import 'package:submersion/features/dive_lab/presentation/info/lab_info.dart';
import 'package:submersion/features/dive_lab/presentation/lab_format.dart';
import 'package:submersion/features/dive_lab/presentation/providers/lab_buoyancy_provider.dart';
import 'package:submersion/features/dive_lab/presentation/providers/lab_request_inputs_provider.dart';
import 'package:submersion/features/dive_lab/presentation/widgets/compare_table.dart';
import 'package:submersion/features/dive_lab/presentation/widgets/lab_runtime_table.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_color_schemes.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_heat_map.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_kit.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_issue_text.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_status_chips.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// Verdict, tiles, the actual | what-if | delta table, tissue strips, gas
/// rows, engine issues, the counterfactual runtime table and notes.
class LabDeltaPanel extends ConsumerWidget {
  const LabDeltaPanel({
    super.key,
    required this.inputs,
    required this.outcome,
    this.recomputing = false,
    this.buoyancy,
    this.error,
    this.planColumns = const [],
    this.plannedOutcome,
  });

  final LabRequestInputs inputs;

  /// Why the latest run produced no outcome; shown in place of the panel so
  /// an engine failure never reads as a run that is still computing.
  final Object? error;

  /// Buoyancy twin verdicts for both timelines; null while unavailable.
  final BuoyancyComparison? buoyancy;

  /// The latest outcome; null until the first run completes.
  final ScenarioOutcome? outcome;

  /// Planned, As dived and the current what-if, shown above the delta table;
  /// empty with no plan showing.
  final List<CompareColumn> planColumns;

  /// The linked plan's outcome, for its schedule; null with no plan showing.
  final PlanOutcome? plannedOutcome;

  /// True while a newer outcome is being computed: the panel dims and shows
  /// a thin progress bar instead of flashing empty.
  final bool recomputing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final colorFn = colorFnForScheme(ref.watch(tissueColorSchemeProvider));
    final value = outcome;
    final loading = recomputing;
    String tankName(String id) => labTankName(l10n, inputs.tanks, id);

    if (value == null) {
      final failure = error;
      if (failure != null && !loading) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '$failure',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.all(16),
        child: loading
            ? Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Text(l10n.diveLab_panel_computing),
                ],
              )
            : const SizedBox.shrink(),
      );
    }

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Verdict(outcome: value, units: units, tankName: tankName),
        const SizedBox(height: 16),
        _Tiles(
          outcome: value,
          units: units,
          tankName: tankName,
          backGasTankId: inputs.tanks
              .where((t) => backmountRoles.contains(t.role))
              .firstOrNull
              ?.id,
        ),
        const SizedBox(height: 16),
        if (planColumns.isNotEmpty) ...[
          PlanSectionHeader(l10n.diveLab_compare_planTable),
          CompareTable(columns: planColumns, units: units),
          const SizedBox(height: 16),
        ],
        PlanSectionHeader(
          l10n.diveLab_panel_delta,
          info: (context) => labDeltaInfo(context.l10n, infoUnits(context)),
        ),
        _DeltaTable(outcome: value, units: units, tankName: tankName),
        const SizedBox(height: 16),
        PlanSectionHeader(
          l10n.diveLab_panel_tissues,
          info: (context) => labTissuesInfo(context.l10n, infoUnits(context)),
        ),
        _TissueStrips(outcome: value, colorFn: colorFn),
        const SizedBox(height: 16),
        PlanSectionHeader(l10n.diveLab_panel_gas),
        _GasRows(outcome: value, units: units, tankName: tankName),
        if (buoyancy != null) ...[
          const SizedBox(height: 16),
          PlanSectionHeader(
            l10n.diveLab_panel_buoyancy,
            info: (context) =>
                labBuoyancyInfo(context.l10n, infoUnits(context)),
          ),
          _BuoyancyRows(comparison: buoyancy!, units: units),
        ],
        if (value.planOutcome != null) ...[
          const SizedBox(height: 16),
          PlanSectionHeader(l10n.diveLab_panel_issues),
          _Issues(planOutcome: value.planOutcome!, units: units),
          const SizedBox(height: 16),
          PlanSectionHeader(l10n.diveLab_panel_runtime),
          LabRuntimeTable(
            outcome: value.planOutcome!,
            units: units,
            runtimeOffsetSeconds: value.branch.runtimeSeconds,
          ),
        ],
        if (plannedOutcome != null) ...[
          const SizedBox(height: 16),
          PlanSectionHeader(l10n.diveLab_compare_plannedSchedule),
          LabRuntimeTable(outcome: plannedOutcome!, units: units),
        ],
        if (value.flags.isNotEmpty) ...[
          const SizedBox(height: 16),
          PlanSectionHeader(l10n.diveLab_panel_notes),
          for (final f in value.flags)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                labFlagText(l10n, f, tankName),
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 2,
          child: loading ? const LinearProgressIndicator(minHeight: 2) : null,
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Opacity(opacity: loading ? 0.6 : 1.0, child: body),
        ),
      ],
    );
  }
}

class _Verdict extends StatelessWidget {
  const _Verdict({
    required this.outcome,
    required this.units,
    required this.tankName,
  });
  final ScenarioOutcome outcome;
  final UnitFormatter units;
  final String Function(String) tankName;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    if (outcome.verdictDeltas.isEmpty) {
      return Text(
        l10n.diveLab_panel_identity,
        style: theme.textTheme.titleSmall,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlanSectionHeader(l10n.diveLab_panel_verdict),
        for (final d in outcome.verdictDeltas)
          Text(
            l10n.diveLab_verdict_item(
              labMetricLabel(l10n, d, tankName),
              labMetricValue(l10n, units, d.metric, d.actual),
              labMetricValue(l10n, units, d.metric, d.counterfactual),
              labDeltaValue(l10n, units, d),
            ),
            style: theme.textTheme.titleSmall,
          ),
      ],
    );
  }
}

class _Tiles extends StatelessWidget {
  const _Tiles({
    required this.outcome,
    required this.units,
    required this.tankName,
    required this.backGasTankId,
  });
  final ScenarioOutcome outcome;
  final UnitFormatter units;
  final String Function(String) tankName;

  /// The dive's back-gas cylinder; the first tank stands in on a dive with
  /// no cylinder in that role.
  final String? backGasTankId;

  ScenarioDelta? _find(DeltaMetric m, {String? tankId}) {
    for (final d in outcome.deltas) {
      if (d.metric == m && (tankId == null || d.tankId == tankId)) return d;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final back =
        backGasTankId ??
        (outcome.consumption.counterfactual.isEmpty
            ? null
            : outcome.consumption.counterfactual.first.tankId);
    final entries = <(String, ScenarioDelta?)>[
      (l10n.diveLab_tile_tts, _find(DeltaMetric.ttsAtBranch)),
      (l10n.diveLab_tile_deco, _find(DeltaMetric.decoTimeAfterBranch)),
      (l10n.diveLab_tile_surfGf, _find(DeltaMetric.surfaceGf)),
      (l10n.diveLab_tile_cns, _find(DeltaMetric.cnsEnd)),
      if (back != null)
        (
          l10n.diveLab_tile_backGas,
          _find(DeltaMetric.tankEndPressure, tankId: back),
        ),
    ];
    return InfoCorner(
      title: l10n.diveLab_panel_delta,
      info: (context) => labTilesInfo(context.l10n, infoUnits(context)),
      child: GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 2.2,
        children: [
          for (final (label, d) in entries)
            PlanStatTile(
              label: label,
              value: d == null
                  ? l10n.diveLab_value_none
                  : labMetricValue(l10n, units, d.metric, d.counterfactual),
              emphasisColor: d == null ? null : labDeltaColor(scheme, d),
            ),
        ],
      ),
    );
  }
}

class _DeltaTable extends StatelessWidget {
  const _DeltaTable({
    required this.outcome,
    required this.units,
    required this.tankName,
  });
  final ScenarioOutcome outcome;
  final UnitFormatter units;
  final String Function(String) tankName;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final header = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.outline,
    );
    Widget cell(String text, {int flex = 1, TextStyle? style, Color? color}) =>
        Expanded(
          flex: flex,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Text(
              text,
              style: (style ?? theme.textTheme.bodySmall)?.copyWith(
                color: color,
              ),
            ),
          ),
        );
    return Column(
      children: [
        Row(
          children: [
            cell('', flex: 2, style: header),
            cell(l10n.diveLab_panel_actual, style: header),
            cell(l10n.diveLab_panel_whatIf, style: header),
            cell(l10n.diveLab_panel_delta, style: header),
          ],
        ),
        const Divider(height: 8),
        for (final d in outcome.deltas)
          Row(
            children: [
              cell(labMetricLabel(l10n, d, tankName), flex: 2),
              cell(labMetricValue(l10n, units, d.metric, d.actual)),
              cell(labMetricValue(l10n, units, d.metric, d.counterfactual)),
              cell(
                labDeltaValue(l10n, units, d),
                color: labDeltaColor(theme.colorScheme, d),
              ),
            ],
          ),
      ],
    );
  }
}

class _TissueStrips extends StatelessWidget {
  const _TissueStrips({required this.outcome, required this.colorFn});
  final ScenarioOutcome outcome;
  final TissueColorFn colorFn;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = Theme.of(context).textTheme.labelSmall;
    Widget strip(String label, List<DecoStatus> statuses) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: style),
        const SizedBox(height: 4),
        if (statuses.isNotEmpty)
          TissueHeatMapStrip(
            decoStatuses: statuses,
            height: 28,
            colorFn: colorFn,
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        strip(l10n.diveLab_panel_actual, outcome.actual.decoStatuses),
        const SizedBox(height: 8),
        strip(l10n.diveLab_panel_whatIf, outcome.counterfactual.decoStatuses),
      ],
    );
  }
}

class _GasRows extends StatelessWidget {
  const _GasRows({
    required this.outcome,
    required this.units,
    required this.tankName,
  });
  final ScenarioOutcome outcome;
  final UnitFormatter units;
  final String Function(String) tankName;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final rows = outcome.consumption.counterfactual;
    if (rows.isEmpty) {
      return Text(l10n.diveLab_gas_unknown, style: theme.textTheme.bodySmall);
    }
    return Column(
      children: [for (final c in rows) _gasRow(context, c, theme, l10n)],
    );
  }

  Widget _gasRow(
    BuildContext context,
    TankConsumption c,
    ThemeData theme,
    AppLocalizations l10n,
  ) {
    final actual = outcome.consumption.actualFor(c.tankId);
    final start = c.startPressureBar;
    final end = c.endPressureBar;
    final reserve = outcome.consumption.reservePressureBar;
    final warn = end != null && end < reserve;
    final sub = <String>[
      if (actual?.endPressureBar != null)
        '${l10n.diveLab_panel_actual}: '
            '${units.formatPressure(actual!.endPressureBar)}',
      if (c.reserveReachedAtSeconds != null)
        l10n.diveLab_gas_reserve(formatLabTime(c.reserveReachedAtSeconds!)),
      if (c.emptyAtSeconds != null)
        l10n.diveLab_gas_empty(formatLabTime(c.emptyAtSeconds!)),
      if (c.source != PressureSource.measured) l10n.diveLab_flag_sacEstimated,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tankName(c.tankId),
                  style: theme.textTheme.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${units.formatPressure(start)} → '
                  '${end == null ? l10n.diveLab_gas_unknown : units.formatPressure(end)}',
                  textAlign: TextAlign.end,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: warn ? theme.colorScheme.error : null,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (sub.isNotEmpty)
            Text(
              sub.join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
        ],
      ),
    );
  }
}

class _Issues extends StatelessWidget {
  const _Issues({required this.planOutcome, required this.units});
  final PlanOutcome planOutcome;
  final UnitFormatter units;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    if (planOutcome.issues.isEmpty) {
      return Text(
        l10n.diveLab_panel_noIssues,
        style: theme.textTheme.bodySmall,
      );
    }
    IconData icon(PlanIssueSeverity s) => switch (s) {
      PlanIssueSeverity.critical => Icons.error,
      PlanIssueSeverity.alert => Icons.warning,
      PlanIssueSeverity.warning => Icons.warning_amber,
      PlanIssueSeverity.info => Icons.info_outline,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final issue in planOutcome.issues)
          PlanWarningRow(
            icon: icon(issue.severity),
            color: planIssueSeverityColor(theme.colorScheme, issue.severity),
            message: planIssueMessage(context, issue, units),
          ),
      ],
    );
  }
}

class _BuoyancyRows extends StatelessWidget {
  const _BuoyancyRows({required this.comparison, required this.units});
  final BuoyancyComparison comparison;
  final UnitFormatter units;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final a = comparison.actual;
    final c = comparison.counterfactual;
    final wing = comparison.wingLiftCapacityKg;
    Color? lowerBetter(double actual, double cf) {
      final d = cf - actual;
      if (d.abs() < 0.05) return null;
      return d < 0 ? AppColors.success : theme.colorScheme.error;
    }

    final rows = <(String, double, double, Color?)>[
      (l10n.diveLab_buoyancy_netAtStop, a.verdict.netKg, c.verdict.netKg, null),
      (
        l10n.diveLab_buoyancy_peakLift,
        a.peakLiftDemandKg,
        c.peakLiftDemandKg,
        wing != null && wing > 0 && c.peakLiftDemandKg > wing
            ? theme.colorScheme.error
            : lowerBetter(a.peakLiftDemandKg, c.peakLiftDemandKg),
      ),
      (
        l10n.diveLab_buoyancy_minDitchable,
        a.minDitchableKg,
        c.minDitchableKg,
        lowerBetter(a.minDitchableKg, c.minDitchableKg),
      ),
    ];
    Widget cell(String text, {int flex = 1, Color? color}) => Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(color: color),
        ),
      ),
    );
    String signed(double d) =>
        '${d > 0.05 ? '+' : (d < -0.05 ? '-' : '')}${units.formatWeight(d.abs())}';
    return Column(
      children: [
        for (final (label, actual, cf, color) in rows)
          Row(
            children: [
              cell(label, flex: 2),
              cell(units.formatWeight(actual)),
              cell(units.formatWeight(cf)),
              cell(signed(cf - actual), color: color),
            ],
          ),
      ],
    );
  }
}
