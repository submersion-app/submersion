import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/info_sheet/dive_terms.dart';
import 'package:submersion/shared/widgets/info_sheet/info_content.dart';

/// The setup accordion's section keys that have an info sheet.
const planSetupSectionKeys = [
  'deco',
  'rates',
  'gas',
  'environment',
  'ccr',
  'scr',
  'pscr',
  'contingencies',
  'dpvTeam',
  'gear',
  'notes',
];

/// The info sheet for the setup section [key] (one of
/// [planSetupSectionKeys]), titled [title] as the accordion shows it.
///
/// Without [showsTurnRule], the contingencies are described as a loop plan
/// shows them, with no turn rule (issue #6258).
InfoContent planSetupSectionInfo(
  AppLocalizations l10n,
  UnitFormatter units,
  String key, {
  required String title,
  bool showsTurnRule = true,
}) {
  final (summary, howToUse, terms) = switch (key) {
    'deco' => (
      l10n.info_plannerSetup_deco_summary,
      l10n.info_plannerSetup_deco_howToUse,
      const [DiveTerm.gradientFactors, DiveTerm.lastStop, DiveTerm.airBreaks],
    ),
    'rates' => (
      l10n.info_plannerSetup_rates_summary,
      l10n.info_plannerSetup_rates_howToUse,
      const [DiveTerm.descentRate, DiveTerm.ascentRate, DiveTerm.ascentStages],
    ),
    'gas' => (
      l10n.info_plannerSetup_gas_summary,
      l10n.info_plannerSetup_gas_howToUse,
      const <DiveTerm>[],
    ),
    'environment' => (
      l10n.info_plannerSetup_environment_summary,
      l10n.info_plannerSetup_environment_howToUse,
      const [
        DiveTerm.salinity,
        DiveTerm.altitudeGroup,
        DiveTerm.surfacePressure,
      ],
    ),
    'ccr' => (
      l10n.info_plannerSetup_ccr_summary,
      l10n.info_plannerSetup_ccr_howToUse,
      const [DiveTerm.setpoint, DiveTerm.setpointSwitchDepth, DiveTerm.diluent],
    ),
    'scr' => (
      l10n.info_plannerSetup_scr_summary,
      l10n.info_plannerSetup_scr_howToUse,
      const [DiveTerm.scrInjectionRate, DiveTerm.vo2],
    ),
    'pscr' => (
      l10n.info_plannerSetup_pscr_summary,
      l10n.info_plannerSetup_pscr_howToUse,
      const [DiveTerm.pscrRatio, DiveTerm.vo2],
    ),
    'contingencies' when !showsTurnRule => (
      l10n.info_plannerSetup_contingenciesLoop_summary,
      l10n.info_plannerSetup_contingenciesLoop_howToUse,
      const <DiveTerm>[],
    ),
    'contingencies' => (
      l10n.info_plannerSetup_contingencies_summary,
      l10n.info_plannerSetup_contingencies_howToUse,
      const [DiveTerm.turnPressure, DiveTerm.turnFraction, DiveTerm.thirds],
    ),
    'dpvTeam' => (
      l10n.info_plannerSetup_dpvTeam_summary,
      l10n.info_plannerSetup_dpvTeam_howToUse,
      const [DiveTerm.dpv],
    ),
    'gear' => (
      l10n.info_plannerSetup_gear_summary,
      l10n.info_plannerSetup_gear_howToUse,
      const [DiveTerm.netBuoyancy],
    ),
    'notes' => (
      l10n.info_plannerSetup_notes_summary,
      l10n.info_plannerSetup_notes_howToUse,
      const <DiveTerm>[],
    ),
    _ => throw ArgumentError.value(key, 'key', 'no info for this section'),
  };
  final gasEntries = key == 'gas'
      ? _gasSetupEntries(l10n, units)
      : diveTermEntries(l10n, units, terms);
  return InfoContent(
    title: title,
    summary: summary,
    terms: gasEntries,
    howToUse: howToUse,
  );
}

List<InfoEntry> _gasSetupEntries(AppLocalizations l10n, UnitFormatter units) {
  String body(DiveTerm term) => diveTermEntry(l10n, units, term).body;

  return [
    InfoEntry(
      term: l10n.divePlanner_gasOptions_sacBottom,
      body: body(DiveTerm.rmv),
    ),
    InfoEntry(
      term: l10n.divePlanner_label_reserve,
      body: body(DiveTerm.reserveGas),
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_sacDeco,
      body: body(DiveTerm.rmv),
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_sacStressed,
      body: l10n.divePlanner_gasOptions_sacStressedHelp,
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_sacStressedFactor,
      body: l10n.divePlanner_gasOptions_sacStressedFactorHelp,
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_sacFactor,
      body: l10n.divePlanner_gasOptions_sacFactorHelp,
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_problemSolvingMinutes,
      body: body(DiveTerm.rockBottom),
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_gasSwitchStopSeconds,
      body: l10n.divePlanner_gasOptions_gasSwitchStopHelp,
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_ppO2Bottom,
      body: body(DiveTerm.ppO2),
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_ppO2Deco,
      body: body(DiveTerm.ppO2),
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_ppO2DecoBand1,
      body: body(DiveTerm.ppO2),
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_ppO2DecoBand2,
      body: body(DiveTerm.ppO2),
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_ppO2DecoBand3,
      body: body(DiveTerm.ppO2),
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_maxO2DepthMeters,
      body: body(DiveTerm.mod),
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_hypercapniaAmv,
      body: body(DiveTerm.hypercapnia),
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_hypercapniaMinutes,
      body: body(DiveTerm.hypercapnia),
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_bestMixEnd,
      body: body(DiveTerm.end),
    ),
    InfoEntry(
      term: l10n.divePlanner_gasOptions_o2Narcotic,
      body: body(DiveTerm.o2Narcotic),
    ),
  ];
}
