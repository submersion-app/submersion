import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/turn_rule_choice.dart';
import 'package:submersion/features/planner/presentation/widgets/turn_rule_choice_label.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/planner_default_number_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/label_with_control.dart';

/// Global defaults for the planner Setup accordion's Contingency fields
/// (issue #3552): the what-if depth and time deviation a new plan starts
/// with, overridable per plan without changing this default.
class PlannerContingencyDefaultsSection extends ConsumerStatefulWidget {
  const PlannerContingencyDefaultsSection({super.key});

  @override
  ConsumerState<PlannerContingencyDefaultsSection> createState() =>
      _PlannerContingencyDefaultsSectionState();
}

class _PlannerContingencyDefaultsSectionState
    extends ConsumerState<PlannerContingencyDefaultsSection> {
  /// The diver picked Custom themselves (issue #5498): keep the dropdown on
  /// Custom while the stored fraction equals a preset's.
  bool _customPinned = false;

  @override
  Widget build(BuildContext context) {
    final units = ref.watch(unitFormatterProvider);
    final settings = ref.watch(
      settingsProvider.select(
        (s) => (
          plannerDeviationDepthDelta: s.plannerDeviationDepthDelta,
          plannerDeviationTimeMinutes: s.plannerDeviationTimeMinutes,
          plannerTurnPressureRule: s.plannerTurnPressureRule,
          plannerTurnPressureFraction: s.plannerTurnPressureFraction,
        ),
      ),
    );
    final notifier = ref.read(settingsProvider.notifier);
    final l10n = context.l10n;

    // TurnRuleChoice.off never reaches this dropdown - it is the per-plan
    // "explicitly off despite the default" choice (issue #3552), meaningless
    // as the default itself, which is just null/"None" here. Quarters and
    // sixths are presets of Custom (issue #5498).
    String choiceLabel(TurnRuleChoice? choice) => choice == null
        ? l10n.plannerCanvas_turnRule_none
        : turnRuleChoiceLabel(l10n, choice);
    final storedChoice = TurnRuleChoice.fromStored(
      settings.plannerTurnPressureRule,
      settings.plannerTurnPressureFraction,
    );
    final choice =
        _customPinned &&
            settings.plannerTurnPressureRule == domain.TurnPressureRule.custom
        ? TurnRuleChoice.custom
        : storedChoice;

    Future<void> pick(TurnRuleChoice? picked) async {
      setState(() => _customPinned = picked == TurnRuleChoice.custom);
      final preset = picked?.presetFraction;
      if (preset != null) {
        await notifier.setPlannerTurnPressureFraction(preset);
      }
      await notifier.setPlannerTurnPressureRule(picked?.rule);
    }

    return Card(
      child: Column(
        children: [
          PlannerDefaultTile(
            label: context.l10n.plannerCanvas_contingency_depthDelta,
            valueText: units.formatDepth(settings.plannerDeviationDepthDelta),
            initialValue: units.convertDepth(
              settings.plannerDeviationDepthDelta,
            ),
            unitSymbol: units.depthSymbol,
            // 0 is a valid "no deviation" default, same as the per-plan
            // field (contingency_settings_section.dart, min: 0).
            accept: PlannerDefaultTile.nonNegative,
            onSaved: (entered) => notifier.setPlannerDeviationDepthDelta(
              units.depthToMeters(entered),
            ),
          ),
          const Divider(height: 1),
          PlannerDefaultTile(
            label: context.l10n.plannerCanvas_contingency_timeDelta,
            valueText:
                '${settings.plannerDeviationTimeMinutes} '
                '${context.l10n.divePlanner_label_minutesUnit}',
            initialValue: settings.plannerDeviationTimeMinutes.toDouble(),
            unitSymbol: context.l10n.divePlanner_label_minutesUnit,
            integer: true,
            accept: PlannerDefaultTile.nonNegative,
            onSaved: (entered) =>
                notifier.setPlannerDeviationTimeMinutes(entered.round()),
          ),
          const Divider(height: 1),
          ListTile(
            dense: true,
            title: LabelWithControl(
              label: Text(l10n.plannerCanvas_contingency_turnRule),
              control: DropdownButton<TurnRuleChoice?>(
                value: choice,
                underline: const SizedBox.shrink(),
                items: [
                  for (final option in <TurnRuleChoice?>[
                    null,
                    TurnRuleChoice.allUsable,
                    TurnRuleChoice.halves,
                    TurnRuleChoice.thirds,
                    TurnRuleChoice.quarters,
                    TurnRuleChoice.sixths,
                    TurnRuleChoice.custom,
                  ])
                    DropdownMenuItem(
                      value: option,
                      child: Text(choiceLabel(option)),
                    ),
                ],
                onChanged: pick,
              ),
            ),
          ),
          if (choice == TurnRuleChoice.custom) ...[
            const Divider(height: 1),
            PlannerDefaultTile(
              label: l10n.plannerCanvas_contingency_turnFraction,
              valueText: (settings.plannerTurnPressureFraction ?? (1 / 3))
                  .toStringAsFixed(2),
              initialValue: settings.plannerTurnPressureFraction ?? (1 / 3),
              unitSymbol: '',
              accept: (v) => v > 0 && v <= 1,
              // A fraction saved here stays Custom, even one a preset has.
              onSaved: (entered) {
                setState(() => _customPinned = true);
                notifier.setPlannerTurnPressureFraction(entered);
              },
            ),
          ],
        ],
      ),
    );
  }
}
