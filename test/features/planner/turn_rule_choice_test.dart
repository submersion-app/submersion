import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/turn_rule_choice.dart';

void main() {
  group('TurnRuleChoice.fromStored', () {
    test('an unset rule is no choice', () {
      expect(TurnRuleChoice.fromStored(null, null), isNull);
      expect(TurnRuleChoice.fromStored(null, 0.25), isNull);
    });

    test('a named rule reads as itself whatever the fraction', () {
      expect(
        TurnRuleChoice.fromStored(domain.TurnPressureRule.off, 0.25),
        TurnRuleChoice.off,
      );
      expect(
        TurnRuleChoice.fromStored(domain.TurnPressureRule.allUsable, null),
        TurnRuleChoice.allUsable,
      );
      expect(
        TurnRuleChoice.fromStored(domain.TurnPressureRule.halves, 0.25),
        TurnRuleChoice.halves,
      );
      expect(
        TurnRuleChoice.fromStored(domain.TurnPressureRule.thirds, 1 / 6),
        TurnRuleChoice.thirds,
      );
    });

    test('custom with a quarter or a sixth reads as the preset', () {
      expect(
        TurnRuleChoice.fromStored(domain.TurnPressureRule.custom, 0.25),
        TurnRuleChoice.quarters,
      );
      expect(
        TurnRuleChoice.fromStored(domain.TurnPressureRule.custom, 1 / 6),
        TurnRuleChoice.sixths,
      );
    });

    test('a sixth that lost precision in storage still reads as sixths', () {
      expect(
        TurnRuleChoice.fromStored(
          domain.TurnPressureRule.custom,
          0.16666666666,
        ),
        TurnRuleChoice.sixths,
      );
    });

    test('any other custom fraction stays custom', () {
      expect(
        TurnRuleChoice.fromStored(domain.TurnPressureRule.custom, 0.2),
        TurnRuleChoice.custom,
      );
      expect(
        TurnRuleChoice.fromStored(domain.TurnPressureRule.custom, null),
        TurnRuleChoice.custom,
      );
      expect(
        TurnRuleChoice.fromStored(domain.TurnPressureRule.custom, 0.17),
        TurnRuleChoice.custom,
      );
    });
  });

  group('TurnRuleChoice storage', () {
    test('presets store as custom with their fraction', () {
      expect(TurnRuleChoice.quarters.rule, domain.TurnPressureRule.custom);
      expect(TurnRuleChoice.quarters.presetFraction, 0.25);
      expect(TurnRuleChoice.sixths.rule, domain.TurnPressureRule.custom);
      expect(TurnRuleChoice.sixths.presetFraction, closeTo(1 / 6, 1e-12));
    });

    test('every other choice stores its own rule and no fraction', () {
      for (final (choice, rule) in [
        (TurnRuleChoice.off, domain.TurnPressureRule.off),
        (TurnRuleChoice.allUsable, domain.TurnPressureRule.allUsable),
        (TurnRuleChoice.halves, domain.TurnPressureRule.halves),
        (TurnRuleChoice.thirds, domain.TurnPressureRule.thirds),
        (TurnRuleChoice.custom, domain.TurnPressureRule.custom),
      ]) {
        expect(choice.rule, rule);
        expect(choice.presetFraction, isNull);
      }
    });

    test('a preset round-trips through storage', () {
      for (final choice in [TurnRuleChoice.quarters, TurnRuleChoice.sixths]) {
        expect(
          TurnRuleChoice.fromStored(choice.rule, choice.presetFraction),
          choice,
        );
      }
    });
  });
}
