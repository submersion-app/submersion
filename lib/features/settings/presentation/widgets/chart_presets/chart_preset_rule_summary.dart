import 'package:submersion/core/constants/app_enums.dart' show DiveMode;
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The short name of a dive mode on a chart preset's rule.
String chartPresetModeLabel(AppLocalizations l10n, DiveMode mode) =>
    switch (mode) {
      DiveMode.oc => l10n.settings_chartPresets_mode_oc,
      DiveMode.ccr => l10n.settings_chartPresets_mode_ccr,
      DiveMode.scr => l10n.settings_chartPresets_mode_scr,
      DiveMode.gauge => l10n.settings_chartPresets_mode_gauge,
      DiveMode.freedive => l10n.enum_diveMode_freedive,
      DiveMode.snorkeling => l10n.enum_diveMode_snorkeling,
      DiveMode.unspecified => l10n.enum_diveMode_unspecified,
    };

String chartPresetHeliumLabel(AppLocalizations l10n, HeliumCondition helium) =>
    switch (helium) {
      HeliumCondition.any => l10n.settings_chartPresets_condition_any,
      HeliumCondition.withHelium => l10n.settings_chartPresets_helium_with,
      HeliumCondition.withoutHelium =>
        l10n.settings_chartPresets_helium_without,
    };

String chartPresetDecoLabel(AppLocalizations l10n, DecoCondition deco) =>
    switch (deco) {
      DecoCondition.any => l10n.settings_chartPresets_condition_any,
      DecoCondition.deco => l10n.settings_chartPresets_deco_deco,
      DecoCondition.noDeco => l10n.settings_chartPresets_deco_noDeco,
    };

/// The conditions [rule] sets, in words: its modes (in the app's own order),
/// then helium, then deco. Empty for a rule that sets none.
List<String> chartPresetRuleConditions(
  AppLocalizations l10n,
  ChartPresetRule rule,
) => [
  for (final mode in DiveMode.values)
    if (rule.modes.contains(mode)) chartPresetModeLabel(l10n, mode),
  if (rule.helium != HeliumCondition.any)
    chartPresetHeliumLabel(l10n, rule.helium),
  if (rule.deco != DecoCondition.any) chartPresetDecoLabel(l10n, rule.deco),
];

/// [rule] in a few words, for a preset's row: its conditions, "Picked by
/// hand" when it sets none, or a note that a newer version wrote it.
String chartPresetRuleSummary(AppLocalizations l10n, ChartPresetRule rule) {
  if (rule.unreadable) return l10n.settings_chartPresets_rule_unreadable;
  if (rule.isEmpty) return l10n.settings_chartPresets_rule_byHand;
  return chartPresetRuleConditions(
    l10n,
    rule,
  ).join(l10n.settings_chartPresets_listSeparator);
}
