import 'package:flutter/material.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_gas_order.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/source_dive_deco_provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Compact "vs. original dive" strip: shown in the results pane whenever the
/// active plan was opened via "What if..." (has a `sourceDiveId`). Compares
/// the live plan outcome against what the diver actually logged.
class PlanSourceDiveCompareStrip extends ConsumerWidget {
  const PlanSourceDiveCompareStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diveAsync = ref.watch(sourceDiveForPlanProvider);
    final dive = diveAsync.valueOrNull;
    if (dive == null) return const SizedBox.shrink();

    final outcome = ref.watch(activePlanOutcomeProvider);
    // .value keeps the last readings through a reload of the source dive.
    final actualTtsSeconds = ref.watch(sourceDiveTtsSecondsProvider).value;
    final actualDecoSeconds = ref.watch(sourceDiveDecoSecondsProvider).value;
    final actualCnsEnd = ref.watch(sourceDiveCnsEndProvider).value;
    final units = ref.watch(unitFormatterProvider);
    final theme = Theme.of(context);

    // The plan's figures in its runtime table's minutes (#5038).
    final planned = planScheduleMinutes(outcome);
    final rows = <_CompareRow>[
      _CompareRow(
        label: context.l10n.plannerCanvas_compare_runtime,
        planned: '${planned.runtime}′',
        actual: dive.measuredRuntime == null
            ? '--'
            : '${dive.measuredRuntime!.inMinutes}′',
      ),
      _CompareRow(
        label: context.l10n.plannerCanvas_compare_maxDepth,
        planned: units.formatDepth(outcome.maxDepth),
        actual: dive.maxDepth == null ? '--' : units.formatDepth(dive.maxDepth),
      ),
      _CompareRow(
        label: context.l10n.divePlanner_label_tts,
        planned: '${planned.tts}′',
        actual: actualTtsSeconds == null
            ? '--'
            : '${(actualTtsSeconds / 60).round()}′',
      ),
      // The hanging inside that TTS. TTS also carries the ascent travel, which
      // the diver's ascent rates set rather than the gas or depth they came
      // here to vary, so the deco figure is the one that isolates the change.
      _CompareRow(
        label: context.l10n.plannerCanvas_compare_deco,
        // Time at the stops, as the logged dive's deco is measured, not the
        // table's stop lines with their travel: like is compared with like.
        planned: '${_decoMinutes(outcome.totalDecoSeconds)}′',
        actual: actualDecoSeconds == null
            ? '--'
            : '${_decoMinutes(actualDecoSeconds)}′',
      ),
      // Breathing gas only: a plan never holds a suit inflation bottle
      // (issue #4243), so there is nothing to compare it with.
      // Nor a surface supply hose (issue #5753), which a plan never holds.
      for (final tank in dive.plannableTanks.inGasOrder)
        if (tank.pressureUsed != null && tank.volume != null)
          _CompareRow(
            label: context.l10n.plannerCanvas_compare_gas(
              tank.name ?? tank.gasMix.localizedName(context.l10n),
            ),
            planned: _plannedGasFor(outcome, tank.id, units),
            // An Avelo Hydrotank's drop is no gas used (issue #4657): the
            // plan's figure stands, with nothing to compare it with.
            actual: tank.role.pressureMeasuresGasUse
                ? units.formatVolume(tank.pressureUsed! * tank.volume!)
                : '--',
          ),
      if (actualCnsEnd != null)
        _CompareRow(
          label: context.l10n.plannerCanvas_compare_cns,
          planned: '${outcome.cnsEnd.round()}%',
          actual: '${actualCnsEnd.round()}%',
        ),
    ];

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.plannerCanvas_sourceCompare_title,
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                Text(
                  context.l10n.plannerCanvas_compare_showOnChart,
                  style: theme.textTheme.labelSmall,
                ),
                Switch(
                  key: const Key('sourceDiveOverlayToggle'),
                  value: ref.watch(showSourceDiveOverlayProvider),
                  onChanged: (v) =>
                      ref.read(showSourceDiveOverlayProvider.notifier).state =
                          v,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Expanded(flex: 2, child: SizedBox.shrink()),
                Expanded(
                  child: Text(
                    context.l10n.plannerCanvas_compare_planned,
                    style: theme.textTheme.labelSmall,
                    textAlign: TextAlign.end,
                  ),
                ),
                Expanded(
                  child: Text(
                    context.l10n.plannerCanvas_compare_actual,
                    style: theme.textTheme.labelSmall,
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(flex: 2, child: Text(row.label)),
                    Expanded(
                      child: Text(row.planned, textAlign: TextAlign.end),
                    ),
                    Expanded(child: Text(row.actual, textAlign: TextAlign.end)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _plannedGasFor(
    PlanOutcome outcome,
    String tankId,
    UnitFormatter units,
  ) {
    final usage = outcome.tankUsages.where((u) => u.tankId == tankId);
    if (usage.isEmpty) return '--';
    return units.formatVolume(usage.first.litersUsed);
  }
}

/// Deco time to the nearest minute, and at least one where any is owed: a
/// planned stop can last seconds (#5929), and 0 would read as no deco.
int _decoMinutes(int seconds) => printedRuntimeMinutes(
  previousMinutes: 0,
  runtimeSeconds: seconds,
  durationSeconds: seconds,
);

class _CompareRow {
  const _CompareRow({
    required this.label,
    required this.planned,
    required this.actual,
  });
  final String label;
  final String planned;
  final String actual;
}
