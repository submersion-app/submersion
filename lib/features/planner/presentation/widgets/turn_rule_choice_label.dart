import 'package:submersion/features/planner/domain/entities/turn_rule_choice.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The name a turn-rule dropdown shows for [choice] (issue #5498).
/// [TurnRuleChoice.off] reuses the "None" wording.
String turnRuleChoiceLabel(AppLocalizations l10n, TurnRuleChoice choice) =>
    switch (choice) {
      TurnRuleChoice.off => l10n.plannerCanvas_turnRule_none,
      TurnRuleChoice.allUsable => l10n.plannerCanvas_turnRule_allUsable,
      TurnRuleChoice.halves => l10n.plannerCanvas_turnRule_halves,
      TurnRuleChoice.thirds => l10n.plannerCanvas_turnRule_thirds,
      TurnRuleChoice.quarters => l10n.plannerCanvas_turnRule_quarters,
      TurnRuleChoice.sixths => l10n.plannerCanvas_turnRule_sixths,
      TurnRuleChoice.custom => l10n.plannerCanvas_turnRule_custom,
    };
