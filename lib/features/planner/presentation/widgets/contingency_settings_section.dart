import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_setting_group.dart';
import 'package:submersion/features/planner/domain/entities/turn_rule_choice.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_setting_scope.dart';
import 'package:submersion/features/planner/presentation/widgets/turn_rule_choice_label.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// Contingency configuration: deviation deltas and, where an open-circuit dive
/// uses it, the turn-pressure rule.
class ContingencySettingsSection extends ConsumerStatefulWidget {
  const ContingencySettingsSection({super.key});

  @override
  ConsumerState<ContingencySettingsSection> createState() =>
      _ContingencySettingsSectionState();
}

class _ContingencySettingsSectionState
    extends ConsumerState<ContingencySettingsSection> {
  late final TextEditingController _fractionController;

  /// The plan whose diver picked Custom, or typed into its fraction field
  /// (issue #5498): keep its dropdown on Custom, with the field showing,
  /// even while the stored fraction equals a preset's, so typing 0.25 does
  /// not snap it to Quarters and take the field away mid-entry. Held by plan
  /// id, so another plan loaded into this section shows its own choice.
  String? _customPinnedPlanId;

  @override
  void initState() {
    super.initState();
    final state = ref.read(divePlanNotifierProvider);
    _fractionController = TextEditingController(
      text: formatRoundedForInput(state.turnPressureFraction ?? (1 / 3), 2),
    );
  }

  @override
  void dispose() {
    _fractionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(divePlanNotifierProvider);
    final units = ref.watch(unitFormatterProvider);
    final notifier = ref.read(divePlanNotifierProvider.notifier);
    final l10n = context.l10n;
    final turnRuleShown = openCircuitSettingShownProvider(
      PlanSettingGroup.contingencies,
    );
    final showsTurnRule = ref.watch(turnRuleShown);
    // The fraction box must come back with what the plan uses. Hiding it drops
    // its error, so text the plan never took, unreadable or out of range, would
    // return unmarked; and another dive may be selected while it is hidden.
    ref.listen(turnRuleShown, (_, _) {
      final stored =
          ref.read(divePlanNotifierProvider).turnPressureFraction ?? (1 / 3);
      final read = readNumber(_fractionController.text, allowNegative: false);
      if (read is NumberValue && read.value == stored) return;
      _fractionController.text = formatRoundedForInput(stored, 2);
    });

    // TurnRuleChoice.off is the explicit "no tracking" choice; a null choice
    // is the unset state and shows the diver's Settings default instead
    // (issue #3552), which may itself resolve to "None". Quarters and sixths
    // are presets of Custom (issue #5498).
    final settingsDefaultRule = ref.watch(plannerTurnPressureRuleProvider);
    final settingsDefaultFraction = ref.watch(
      plannerTurnPressureFractionProvider,
    );
    String choiceLabel(TurnRuleChoice? choice) {
      if (choice != null) return turnRuleChoiceLabel(l10n, choice);
      final fallback = TurnRuleChoice.fromStored(
        settingsDefaultRule,
        settingsDefaultFraction,
      );
      return l10n.divePlanner_label_defaultWithValue(
        fallback == null
            ? l10n.plannerCanvas_turnRule_none
            : turnRuleChoiceLabel(l10n, fallback),
      );
    }

    final storedChoice = TurnRuleChoice.fromStored(
      state.turnPressureRule,
      state.turnPressureFraction,
    );
    final choice =
        _customPinnedPlanId == state.id &&
            state.turnPressureRule == domain.TurnPressureRule.custom
        ? TurnRuleChoice.custom
        : storedChoice;

    void pick(TurnRuleChoice? picked) {
      setState(
        () => _customPinnedPlanId = picked == TurnRuleChoice.custom
            ? state.id
            : null,
      );
      if (picked == null) {
        notifier.updateContingencies(clearTurnRule: true);
        return;
      }
      final preset = picked.presetFraction;
      if (preset != null) {
        _fractionController.text = formatRoundedForInput(preset, 2);
      }
      notifier.updateContingencies(turnRule: picked.rule, turnFraction: preset);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.plannerCanvas_contingency_title.toUpperCase(),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.outline,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 8),
          // One field per row, like every other PlanNumberField in the Setup
          // accordion: pairing two in a Row (as this used to) overflows at
          // the accordion's usual narrow widths - the field's fixed-width
          // box and unit alone already approach the row's whole budget.
          PlanNumberField(
            label: l10n.plannerCanvas_contingency_depthDelta,
            value: state.deviationDepthDelta != null
                ? units.convertDepth(state.deviationDepthDelta!)
                : null,
            hintValue: units.convertDepth(
              ref.watch(plannerDeviationDepthDeltaProvider),
            ),
            suffixText: units.depthSymbol,
            min: 0,
            onChanged: (value) => notifier.updateContingencies(
              depthDelta: value != null ? units.depthToMeters(value) : null,
              clearDepthDelta: value == null,
            ),
          ),
          PlanNumberField(
            label: l10n.plannerCanvas_contingency_timeDelta,
            value: state.deviationTimeMinutes?.toDouble(),
            hintValue: ref
                .watch(plannerDeviationTimeMinutesProvider)
                .toDouble(),
            suffixText: l10n.divePlanner_label_minutesUnit,
            isInteger: true,
            min: 0,
            onChanged: (value) => notifier.updateContingencies(
              timeMinutes: value?.round(),
              clearTimeMinutes: value == null,
            ),
          ),
          // Turn pressure is only computed for a back gas, a role no
          // cylinder has on a loop plan (TankRoleResolver), so a loop dive
          // shows its rule only where another dive of the series would take
          // it (issue #6258). The stored rule is kept.
          if (showsTurnRule) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<TurnRuleChoice?>(
                    // Keyed by the choice: initialValue is read once, and a
                    // preset typed into the custom field changes it from below.
                    key: ValueKey(choice),
                    initialValue: choice,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10n.plannerCanvas_contingency_turnRule,
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (final option in <TurnRuleChoice?>[
                        null,
                        ...TurnRuleChoice.values,
                      ])
                        DropdownMenuItem(
                          value: option,
                          child: Text(
                            choiceLabel(option),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: pick,
                  ),
                ),
                if (choice == TurnRuleChoice.custom) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: NumberField(
                      controller: _fractionController,
                      decoration: InputDecoration(
                        labelText: l10n.plannerCanvas_contingency_turnFraction,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (read) {
                        if (read is! NumberValue) return;
                        final parsed = read.value;
                        if (parsed <= 0 || parsed > 1) return;
                        if (_customPinnedPlanId != state.id) {
                          setState(() => _customPinnedPlanId = state.id);
                        }
                        notifier.updateContingencies(turnFraction: parsed);
                      },
                    ),
                  ),
                ],
              ],
            ),
            if (state.mode != domain.PlanMode.oc) ...[
              const SizedBox(height: Spacing.s4),
              const OpenCircuitOnlyNote(),
            ],
          ],
        ],
      ),
    );
  }
}
