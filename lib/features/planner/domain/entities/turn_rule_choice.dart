import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;

/// The turn-pressure rule as the diver picks it (issue #5498).
///
/// Quarters and sixths are presets of [domain.TurnPressureRule.custom] with a
/// fixed fraction, not stored rules of their own: the rule is stored by name
/// and read with `values.byName`, so a new stored value would make an older
/// app version throw on a synced plan, a plan file or a settings row. Custom
/// plus a fraction is a value every reader already understands.
enum TurnRuleChoice {
  off(domain.TurnPressureRule.off),
  allUsable(domain.TurnPressureRule.allUsable),
  halves(domain.TurnPressureRule.halves),
  thirds(domain.TurnPressureRule.thirds),
  quarters(domain.TurnPressureRule.custom, presetFraction: 0.25),
  sixths(domain.TurnPressureRule.custom, presetFraction: 1 / 6),
  custom(domain.TurnPressureRule.custom);

  const TurnRuleChoice(this.rule, {this.presetFraction});

  /// The rule this choice is stored as.
  final domain.TurnPressureRule rule;

  /// The fraction a preset stores with [rule], or null for a choice that
  /// leaves the stored fraction alone.
  final double? presetFraction;

  /// A stored fraction counts as a preset's within this distance: a sixth
  /// round-trips through a REAL column and JSON, so it never compares equal.
  static const double presetTolerance = 1e-6;

  /// The choice a stored [rule] and [fraction] read as, or null when no rule
  /// is set (the plan follows the diver's Settings default).
  static TurnRuleChoice? fromStored(
    domain.TurnPressureRule? rule,
    double? fraction,
  ) {
    if (rule == null) return null;
    if (rule == domain.TurnPressureRule.custom && fraction != null) {
      for (final preset in const [quarters, sixths]) {
        if ((fraction - preset.presetFraction!).abs() <= presetTolerance) {
          return preset;
        }
      }
    }
    return switch (rule) {
      domain.TurnPressureRule.off => off,
      domain.TurnPressureRule.allUsable => allUsable,
      domain.TurnPressureRule.halves => halves,
      domain.TurnPressureRule.thirds => thirds,
      domain.TurnPressureRule.custom => custom,
    };
  }
}
