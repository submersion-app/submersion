import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_calculator.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_assumptions_sheet.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_units.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The names the divers of an overhead plan are shown with, in order: the
/// active diver is "You", a buddy without a name "Diver n".
List<String> overheadDiverNames(
  BuildContext context,
  List<OverheadDiver> divers,
) {
  final l10n = context.l10n;
  var buddy = 0;
  return [
    for (final d in divers)
      if (d.isActive)
        l10n.plannerOverhead_team_you
      else if (d.name.trim().isEmpty)
        l10n.plannerOverhead_team_defaultName(++buddy)
      else
        () {
          buddy++;
          return d.name.trim();
        }(),
  ];
}

/// Per diver the turn pressure by rule, the pressure expected at the turn and
/// the worst case the check found, with a status; the turn time; and the
/// way to the assumptions (issue #5534).
class OverheadResultCard extends StatelessWidget {
  const OverheadResultCard({
    super.key,
    required this.outcome,
    required this.units,
    this.currentsToCheck = 0,
  });

  final OverheadOutcome outcome;
  final OverheadUnits units;

  /// How many currents after a T the plan suggests and the diver has not
  /// confirmed yet (issue #6156): the numbers below rest on them.
  final int currentsToCheck;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final status = StatusColors.of(context);
    final turnMinutes = (outcome.turnSeconds / 60).floor().toString();
    final names = overheadDiverNames(context, [
      for (final d in outcome.divers) d.diver,
    ]);
    final header = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    Widget cell(String text, {TextStyle? style, TextAlign? align}) => Padding(
      padding: const EdgeInsetsDirectional.only(
        start: Spacing.s8,
        top: Spacing.s4,
        bottom: Spacing.s4,
      ),
      child: Text(text, style: style, textAlign: align ?? TextAlign.end),
    );

    return Column(
      key: const Key('overheadResult'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          outcome.fraction == null
              ? l10n.plannerOverhead_result_noRule
              : outcome.turnedByRule
              ? l10n.plannerOverhead_result_turnAt(turnMinutes)
              : l10n.plannerOverhead_result_turnEnd(turnMinutes),
          style: theme.textTheme.titleSmall,
        ),
        if (outcome.currentFactor > 1 && outcome.adjustedFraction != null)
          Text(
            l10n.plannerOverhead_result_adjusted(
              units.percent(outcome.adjustedFraction!),
            ),
            style: theme.textTheme.bodySmall,
          ),
        if (currentsToCheck > 0)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s4),
            child: Row(
              children: [
                Icon(
                  Icons.help_outline,
                  size: Spacing.s16,
                  color: status.warn.accent,
                ),
                const SizedBox(width: Spacing.s4),
                Expanded(
                  child: Text(
                    l10n.plannerOverhead_result_checkCurrents(currentsToCheck),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: Spacing.s8),
        Table(
          // The pressures take what they need; the name and the worst case,
          // with its status word, share the rest, so neither breaks inside
          // a word on a narrow pane.
          columnWidths: const {
            0: FlexColumnWidth(),
            1: IntrinsicColumnWidth(),
            2: IntrinsicColumnWidth(),
            3: FlexColumnWidth(1.6),
          },
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              children: [
                cell(
                  l10n.plannerOverhead_col_diver,
                  style: header,
                  align: TextAlign.start,
                ),
                cell(l10n.plannerOverhead_col_turn, style: header),
                cell(l10n.plannerOverhead_col_atTurn, style: header),
                cell(l10n.plannerOverhead_col_worstCase, style: header),
              ],
            ),
            for (final (i, d) in outcome.divers.indexed)
              TableRow(
                children: [
                  cell(names[i], align: TextAlign.start),
                  cell(
                    d.turnByRuleBar == null
                        ? '--'
                        : units.pressure(d.turnByRuleBar!),
                  ),
                  cell(units.pressure(d.pressureAtTurnBar)),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      cell(
                        l10n.plannerOverhead_result_needs(
                          units.volume(d.haveLiters),
                          units.need(d.needLiters),
                        ),
                      ),
                      // Status is an icon and a word, never colour alone.
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            d.covered ? Icons.check_circle : Icons.error,
                            size: Spacing.s16,
                            color: d.covered
                                ? status.ok.accent
                                : status.alert.accent,
                          ),
                          const SizedBox(width: Spacing.s4),
                          // Wraps in a narrow column instead of overflowing.
                          Flexible(
                            child: Text(
                              d.covered
                                  ? l10n.plannerOverhead_status_ok
                                  : l10n.plannerOverhead_status_short,
                              style: theme.textTheme.labelSmall,
                              textAlign: TextAlign.end,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: Spacing.s4),
        Text(
          // A solo plan checks only the diver's own exit (spec, step 10).
          outcome.divers.length > 1
              ? l10n.plannerOverhead_result_legend
              : l10n.plannerOverhead_result_legendSolo,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('overheadAssumptions'),
            icon: const Icon(Icons.functions),
            label: Text(l10n.plannerOverhead_result_assumptions),
            onPressed: () => showOverheadAssumptionsSheet(
              context,
              outcome: outcome,
              units: units,
            ),
          ),
        ),
      ],
    );
  }
}
