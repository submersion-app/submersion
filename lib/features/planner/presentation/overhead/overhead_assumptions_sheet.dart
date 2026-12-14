import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_calculator.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_passage_names.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_result_card.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_units.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Every input, intermediate value and formula behind an overhead plan's
/// numbers, and the limits of the method (issue #5534). Shows no advice and
/// no limiting fraction (D7).
Future<void> showOverheadAssumptionsSheet(
  BuildContext context, {
  required OverheadOutcome outcome,
  required OverheadUnits units,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.7,
    maxChildSize: 0.95,
    builder: (context, controller) => _AssumptionsSheet(
      outcome: outcome,
      units: units,
      controller: controller,
    ),
  ),
);

class _AssumptionsSheet extends StatelessWidget {
  const _AssumptionsSheet({
    required this.outcome,
    required this.units,
    required this.controller,
  });

  final OverheadOutcome outcome;
  final OverheadUnits units;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final o = outcome;
    final names = overheadDiverNames(context, [
      for (final d in o.divers) d.diver,
    ]);
    // Each passage with a current, as entered: the factor k and the
    // adjusted rule come from these (D16).
    final currents = [
      for (final p in o.route.passages)
        if ((p.info.currentMetersPerMinute ?? 0) != 0) p,
    ];

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: Spacing.s16, bottom: Spacing.s4),
      child: Text(text, style: theme.textTheme.titleSmall),
    );
    Widget line(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s2),
      child: Text(text, style: theme.textTheme.bodyMedium),
    );

    return ListView(
      key: const Key('overheadAssumptionsSheet'),
      controller: controller,
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        0,
        Spacing.s16,
        Spacing.s24,
      ),
      children: [
        Text(
          l10n.plannerOverhead_result_assumptions,
          style: theme.textTheme.titleLarge,
        ),
        heading(l10n.plannerOverhead_sheet_inputs),
        line(
          o.fraction == null
              ? l10n.plannerOverhead_sheet_noRule
              : l10n.plannerOverhead_sheet_rule(units.percent(o.fraction!)),
        ),
        // A current that stops the team leaves no exit to time: k is not
        // computed, and the blocked-by-current issue says so.
        if (currents.isNotEmpty && o.blockedByCurrent)
          line(l10n.plannerOverhead_sheet_currentBlocked)
        // k, f and f' whenever a current is entered, also where it does
        // not slow the exit and so leaves the rule as it is (D16).
        else if (o.fraction != null && currents.isNotEmpty)
          line(
            o.currentFactor > 1
                ? l10n.plannerOverhead_sheet_current(
                    units.factor(o.currentFactor),
                    units.percent(o.adjustedFraction!),
                  )
                : l10n.plannerOverhead_sheet_currentNoEffect(
                    units.factor(o.currentFactor),
                    units.percent(o.fraction!),
                  ),
          ),
        line(l10n.plannerOverhead_sheet_stress(units.factor(o.stressFactor))),
        line(
          l10n.plannerOverhead_sheet_problemSolving(
            o.problemSolvingMinutes.round().toString(),
          ),
        ),
        line(l10n.plannerOverhead_sheet_reserve(units.pressure(o.reserveBar))),
        if (currents.isNotEmpty)
          line(l10n.plannerOverhead_sheet_pace(units.speed(o.route.paceMpm))),
        for (final p in currents)
          line(
            l10n.plannerOverhead_sheet_passageCurrent(
              overheadPassageName(l10n, p),
              p.info.currentMetersPerMinute! > 0
                  ? l10n.plannerOverhead_currentOut
                  : l10n.plannerOverhead_currentIn,
              units.speed(p.info.currentMetersPerMinute!.abs()),
            ),
          ),
        heading(l10n.plannerOverhead_sheet_divers),
        for (final (i, d) in o.divers.indexed)
          line(
            l10n.plannerOverhead_sheet_diver(
              names[i],
              units.volume(d.diver.startLiters),
              units.volume(d.diver.floorLiters),
              units.volume(d.diver.usableLiters),
              d.shareLiters == null ? '--' : units.volume(d.shareLiters!),
              units.sac(d.diver.stressedSacLitersPerMinute),
            ),
          ),
        heading(l10n.plannerOverhead_sheet_formulas),
        line(l10n.plannerOverhead_sheet_f1),
        line(l10n.plannerOverhead_sheet_f2),
        line(l10n.plannerOverhead_sheet_f3),
        line(l10n.plannerOverhead_sheet_f4),
        line(l10n.plannerOverhead_sheet_f5),
        line(l10n.plannerOverhead_sheet_f6),
        line(l10n.plannerOverhead_sheet_f7),
        heading(l10n.plannerOverhead_sheet_limits),
        line(l10n.plannerOverhead_sheet_l1),
        line(l10n.plannerOverhead_sheet_l2),
        line(l10n.plannerOverhead_sheet_l3),
        line(l10n.plannerOverhead_sheet_l4),
        line(l10n.plannerOverhead_sheet_l5),
      ],
    );
  }
}
