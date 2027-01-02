import 'package:submersion/core/deco/deco_ppo2_limits.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/entities/plan_setting_group.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/info_sheet/dive_terms.dart';
import 'package:submersion/shared/widgets/info_sheet/info_content.dart';

/// The planner's gas settings that have help, in the order of a plan's Gas
/// section. A group of rows behind a Default/Off/Custom choice is one field.
enum GasSetupField {
  bottomRmv,
  reserve,
  decoRmv,
  stressedRmv,
  stressedRmvFactor,
  rmvFactor,
  problemSolvingTime,
  gasSwitchStop,
  ppO2Bands,
  ppO2Bottom,
  ppO2Deco,
  maxO2Depth,
  hypercapnia,
  bestMixEnd,
  o2Narcotic,
}

/// The rows of the Planner defaults page's gas card, in its order.
const plannerDefaultGasFields = [
  GasSetupField.bottomRmv,
  GasSetupField.decoRmv,
  GasSetupField.stressedRmvFactor,
  GasSetupField.rmvFactor,
  GasSetupField.problemSolvingTime,
  GasSetupField.gasSwitchStop,
  GasSetupField.bestMixEnd,
  GasSetupField.reserve,
  GasSetupField.ppO2Bands,
  GasSetupField.hypercapnia,
];

/// The gas settings the selected plan's Gas section shows right now.
final planGasSetupFieldsProvider = Provider<List<GasSetupField>>((ref) {
  final plan = ref.watch(divePlanNotifierProvider);
  final showsRmvFactor = ref.watch(
    openCircuitSettingShownProvider(PlanSettingGroup.gas),
  );
  final bandsReplaceDecoPpO2 = resolveDecoLayerEnabled(
    settingsEnabled: ref.watch(ppO2DecoBandsEnabledProvider),
    explicitlyOff: plan.ppO2DecoBandsExplicitlyOff,
    hasCustomValue: hasCustomDecoBands(
      plan.ppO2DecoBand1,
      plan.ppO2DecoBand2,
      plan.ppO2DecoBand3,
    ),
  );
  return [
    for (final field in GasSetupField.values)
      if (switch (field) {
        GasSetupField.rmvFactor => showsRmvFactor,
        GasSetupField.ppO2Deco => !bandsReplaceDecoPpO2,
        GasSetupField.hypercapnia => plan.mode != PlanMode.oc,
        _ => true,
      })
        field,
  ];
});

/// The help of [field], under the name its row or heading carries.
InfoEntry gasSetupEntry(
  AppLocalizations l10n,
  UnitFormatter units,
  GasSetupField field,
) {
  String body(DiveTerm term) => diveTermEntry(l10n, units, term).body;

  final (term, text) = switch (field) {
    GasSetupField.bottomRmv => (
      l10n.divePlanner_gasOptions_sacBottom,
      body(DiveTerm.rmv),
    ),
    GasSetupField.reserve => (
      l10n.divePlanner_label_reserve,
      body(DiveTerm.reserveGas),
    ),
    GasSetupField.decoRmv => (
      l10n.divePlanner_gasOptions_sacDeco,
      body(DiveTerm.rmv),
    ),
    GasSetupField.stressedRmv => (
      l10n.divePlanner_gasOptions_sacStressed,
      l10n.divePlanner_gasOptions_sacStressedHelp,
    ),
    GasSetupField.stressedRmvFactor => (
      l10n.divePlanner_gasOptions_sacStressedFactor,
      l10n.divePlanner_gasOptions_sacStressedFactorHelp,
    ),
    GasSetupField.rmvFactor => (
      l10n.divePlanner_gasOptions_sacFactor,
      l10n.divePlanner_gasOptions_sacFactorHelp,
    ),
    GasSetupField.problemSolvingTime => (
      l10n.divePlanner_gasOptions_problemSolvingMinutes,
      l10n.divePlanner_gasOptions_problemSolvingHelp,
    ),
    GasSetupField.gasSwitchStop => (
      l10n.divePlanner_gasOptions_gasSwitchStopSeconds,
      l10n.divePlanner_gasOptions_gasSwitchStopHelp,
    ),
    GasSetupField.ppO2Bands => (
      l10n.settings_decompression_ppO2BandsTitle,
      l10n.divePlanner_gasOptions_ppO2BandsHelp,
    ),
    GasSetupField.ppO2Bottom => (
      l10n.divePlanner_gasOptions_ppO2Bottom,
      body(DiveTerm.ppO2),
    ),
    GasSetupField.ppO2Deco => (
      l10n.divePlanner_gasOptions_ppO2Deco,
      body(DiveTerm.ppO2),
    ),
    GasSetupField.maxO2Depth => (
      l10n.settings_decompression_ppO2BandsDialog_maxO2DepthLabel,
      body(DiveTerm.mod),
    ),
    GasSetupField.hypercapnia => (
      l10n.settings_decompression_hypercapniaTitle,
      l10n.divePlanner_gasOptions_hypercapniaHelp,
    ),
    GasSetupField.bestMixEnd => (
      l10n.divePlanner_gasOptions_bestMixEnd,
      body(DiveTerm.end),
    ),
    GasSetupField.o2Narcotic => (
      l10n.divePlanner_gasOptions_o2Narcotic,
      body(DiveTerm.o2Narcotic),
    ),
  };
  return InfoEntry(term: term, body: text);
}
