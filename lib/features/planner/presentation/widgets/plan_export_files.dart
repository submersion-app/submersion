import 'dart:convert';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/features/planner/domain/entities/stored_series.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/data/services/plan_file_names.dart';
import 'package:submersion/features/planner/data/services/plan_slate_overhead.dart';
import 'package:submersion/features/planner/data/services/plan_slate_pdf_service.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_export_actions.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_issue_text.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// [plan] as a `.subplan` file. An overhead plan's generated segments are
/// built again at the rates [config] flies, as a save builds them: a plan
/// stored before the diver's rates changed carries them at the old ones,
/// and an older build reads them in place of the route (issue #5534).
PlanExportFile subplanExport(DivePlan plan, PlanEngineConfig config) => (
  bytes: utf8.encode(planToSubplanJson(planForStorage(plan, config))),
  fileName: subplanFileName(plan.name),
  mimeType: 'application/json',
);

/// [series] as a `.subplan` file, each dive's generated segments built as
/// [subplanExport] builds them.
PlanExportFile seriesExport(StoredSeries series, PlanEngineConfig config) => (
  bytes: utf8.encode(
    seriesToSubplanJson(
      series.copyWith(
        dives: [
          for (final dive in series.dives)
            dive.copyWith(plan: planForStorage(dive.plan, config)),
        ],
      ),
    ),
  ),
  fileName: subplanFileName(series.name),
  mimeType: 'application/json',
);

/// The open plan as a `.subplan` file, read from the plan as it is now.
PlanExportFile planFileExport(WidgetRef ref) {
  final config = ref.read(planEngineConfigProvider);
  return subplanExport(
    divePlanForStorage(ref.read(divePlanNotifierProvider), config),
    config,
  );
}

/// The slate's headings in the active locale. Read before the destination
/// sheet opens, since the export builds after it closes and must not reach
/// back into a context across that gap.
PlanSlateLabels planSlateLabels(AppLocalizations l10n) => PlanSlateLabels(
  gasName: (gas) => gas.localizedName(l10n),
  runtimeTable: l10n.divePlanner_label_decoSchedule,
  gasPlan: l10n.divePlanner_label_gasConsumption,
  contingencies: l10n.plannerCanvas_contingency_title,
  lostGasLabel: l10n.plannerCanvas_contingency_lostGas,
  rangeTable: l10n.plannerCanvas_range_title,
  bailout: l10n.plannerCanvas_bailout_title,
  duration: l10n.plannerCanvas_table_duration,
  depth: l10n.plannerCanvas_table_depth,
  runtime: l10n.plannerCanvas_table_runtime,
  gas: l10n.plannerCanvas_table_gas,
  turnAt: l10n.plannerCanvas_slate_turn,
  minGas: l10n.plannerCanvas_slate_minGas,
  problemSolving: l10n.plannerCanvas_slate_problemSolving,
  noTurnRule: l10n.plannerCanvas_slate_noTurnRule,
  noStartPressure: l10n.plannerCanvas_slate_noStartPressure,
  noVolume: l10n.plannerCanvas_slate_noVolume,
  gasLimitsNoStartPressure: l10n.plannerCanvas_gas_limitsNoStartPressure,
  base: l10n.plannerCanvas_range_base,
  notes: l10n.planAnnotation_slate_title,
  note: l10n.planAnnotation_slate_note,
  minutes: l10n.pdf_minutes,
  maxPrefix: l10n.pdf_slateMax,
  noEligibleBailoutGas: l10n.plannerCanvas_issue_noEligibleBailoutGas,
  usedReading: l10n.plannerCanvas_gas_usedReading,
  endReading: l10n.plannerCanvas_gas_endReading,
  problemSolvingReading: l10n.plannerCanvas_gas_problemSolvingReading,
  bailoutWorstCase: (minutes, depth) => planSlatePdfSafeMinuteMarks(
    l10n.plannerCanvas_bailout_worstCase(minutes, depth),
  ),
  bailoutTts: (minutes) =>
      planSlatePdfSafeMinuteMarks(l10n.plannerCanvas_bailout_tts(minutes)),
  bailoutRequired: l10n.plannerCanvas_bailout_required,
  bailoutUsableOfTotal: l10n.plannerCanvas_bailout_usableOfTotal,
  bailoutInsufficient: l10n.plannerCanvas_bailout_insufficient,
  bailoutSchedule: l10n.plannerCanvas_bailout_schedule,
  decoZoneFrom: l10n.plannerCanvas_results_decoZoneFrom,
  ppO2: l10n.plannerCanvas_table_ppO2,
  end: l10n.plannerCanvas_table_end,
  cylinderStart: l10n.diveLog_cylinders_figureStart('').trim(),
  cylinderUsed: l10n.diveLog_cylinders_figureUsed('').trim(),
  cylinderEnd: l10n.diveLog_cylinders_figureEnd('').trim(),
  profile: l10n.plannerMission_profile_title,
  plannerSettings: l10n.insights_gas_tankConfig_configurationHeading,
  overhead: PlanSlateOverheadLabels(
    team: l10n.plannerOverhead_team_title,
    diver: l10n.plannerOverhead_col_diver,
    start: l10n.plannerOverhead_col_start,
    turn: l10n.plannerOverhead_col_turn,
    atTurn: l10n.plannerOverhead_col_atTurn,
    worstCase: l10n.plannerOverhead_col_worstCase,
    you: l10n.plannerOverhead_team_you,
    defaultName: l10n.plannerOverhead_team_defaultName,
    sketch: l10n.plannerOverhead_sketch_title,
    entrance: l10n.plannerOverhead_sketch_entrance,
    turnMark: l10n.plannerOverhead_sketch_turn,
    assumptions: l10n.plannerOverhead_slate_assumptions,
    noRule: l10n.plannerOverhead_slate_noRule,
    turnAt: l10n.plannerOverhead_result_turnAt,
    turnEnd: l10n.plannerOverhead_result_turnEnd,
    turnNoRule: l10n.plannerOverhead_result_noRule,
    adjusted: l10n.plannerOverhead_result_adjusted,
    disclaimer: l10n.plannerOverhead_slate_disclaimer,
    warning: (issue, units) => planIssueText(l10n, issue, units),
  ),
);

/// The open plan's slate PDF, rendered from the plan as it is now. Null when
/// another plan took its place while the results landed.
Future<PlanExportFile?> planSlateExport(
  WidgetRef ref, {
  required PlanSlateLabels labels,
  required PdfLocalization localization,
  PlanSlatePdfFormat format = PlanSlatePdfFormat.printable,
}) async {
  // The diver can leave the canvas while the results land, which ends [ref].
  final container = ProviderScope.containerOf(ref.context, listen: false);
  final results = await planSlateResults(container);
  if (results == null) return null;
  final state = results.state;
  // The plan's own values, else the diver's Settings defaults (#3552).
  final resolved = container.read(resolvedPlanEngineConfigProvider);
  final plan = divePlanFromState(state);
  final series = buildCanvasSeries(
    plan: plan,
    outcome: results.outcome,
    config: resolved,
  );
  final units = UnitFormatter(container.read(settingsProvider));
  final bytes = await const PlanSlatePdfService().buildSlate(
    plan: plan,
    outcome: results.outcome,
    localization: localization,
    deviations: results.deviations,
    lostGas: results.lostGas,
    rangeTable: results.rangeTable,
    bailout: results.bailout,
    units: units,
    labels: labels,
    deviationDepthDelta: resolved.deviationDepthDelta,
    deviationTimeMinutes: resolved.deviationTimeMinutes,
    gfLow: resolved.gfLow,
    gfHigh: resolved.gfHigh,
    profile: [
      for (final point in series.profile)
        PlanSlateProfilePoint(point.timeSeconds, point.depth),
    ],
    settings: _planSlateSettings(plan, resolved, units),
    format: format,
  );
  return (
    bytes: bytes,
    fileName: planSlateFileName(state.name),
    mimeType: 'application/pdf',
  );
}

List<PlanSlateSetting> _planSlateSettings(
  DivePlan plan,
  PlanEngineConfig config,
  UnitFormatter units,
) {
  String minutes(int seconds) => '${(seconds / 60).round()} min';
  final airBreaks = config.airBreaksFor(plan);
  final turnRule = config.turnPressureRuleFor(plan);
  final turn = turnRule == null
      ? 'Off'
      : turnRule == TurnPressureRule.custom
      ? 'Custom (${((config.turnPressureFractionFor(plan) ?? 1 / 3) * 100).round()}%)'
      : turnRule.name;

  final rows = <PlanSlateSetting>[
    PlanSlateSetting('GF low / high', '${config.gfLow} / ${config.gfHigh}'),
    PlanSlateSetting(
      'Working ppO2',
      '${config.ppO2Working.toStringAsFixed(2)} bar',
    ),
    PlanSlateSetting('Deco ppO2', '${config.ppO2Deco.toStringAsFixed(2)} bar'),
    PlanSlateSetting('Descent rate', units.formatDepthRate(config.descentRate)),
    PlanSlateSetting('Ascent rate', units.formatDepthRate(config.ascentRate)),
    PlanSlateSetting(
      'Intermediate ascent rate',
      units.formatDepthRate(config.intermediateAscentRate),
    ),
    PlanSlateSetting(
      'Shallow ascent rate',
      units.formatDepthRate(config.shallowAscentRate),
    ),
    PlanSlateSetting(
      'Final ascent rate',
      units.formatDepthRate(config.finalAscentRate),
    ),
    PlanSlateSetting('Last stop', units.formatDepth(config.lastStopDepth)),
    PlanSlateSetting('Gas-switch stop', minutes(config.gasSwitchStopSeconds)),
    PlanSlateSetting('Bottom RMV', units.formatRmv(config.sacBottom)),
    PlanSlateSetting('Deco RMV', units.formatRmv(config.sacDeco)),
    PlanSlateSetting(
      'Stressed RMV',
      units.formatRmv(config.sacStressedFor(plan)),
    ),
    PlanSlateSetting(
      'Stressed RMV factor',
      '${config.sacStressedFactor.toStringAsFixed(1)}x',
    ),
    PlanSlateSetting('Problem solving', '${config.problemSolvingMinutes} min'),
    PlanSlateSetting(
      'Deviation depth',
      units.formatDepth(config.deviationDepthDelta),
    ),
    PlanSlateSetting('Deviation time', '${config.deviationTimeMinutes} min'),
    PlanSlateSetting(
      'Reserve pressure',
      units.formatPressure(config.reservePressure),
    ),
    PlanSlateSetting('Buddy factor', config.buddyFactor.toStringAsFixed(1)),
    PlanSlateSetting('Turn-pressure rule', turn),
    PlanSlateSetting(
      'Air breaks',
      airBreaks == null
          ? 'Off'
          : '${minutes(airBreaks.o2Seconds)} O2 / ${minutes(airBreaks.breakSeconds)} break',
    ),
    PlanSlateSetting('Gas model', config.gasModel.name),
    PlanSlateSetting('CNS warning', '${config.cnsWarningThreshold}%'),
    PlanSlateSetting('O2 narcotic', config.o2Narcotic ? 'Yes' : 'No'),
    PlanSlateSetting('END limit', units.formatDepth(config.endLimitMeters)),
    PlanSlateSetting(
      'Best-mix END',
      units.formatDepth(config.bestMixEndMeters),
    ),
    PlanSlateSetting('Water', plan.waterType?.displayName ?? 'Salt Water'),
    if (plan.salinityPpt != null)
      PlanSlateSetting(
        'Salinity',
        '${plan.salinityPpt!.toStringAsFixed(1)} ppt',
      ),
    PlanSlateSetting(
      'Altitude',
      plan.altitude == null ? 'Sea level' : units.formatDepth(plan.altitude),
    ),
  ];

  if (config.ppO2DecoBandsEnabled) {
    rows.add(
      PlanSlateSetting(
        'Deco ppO2 bands',
        '${config.ppO2DecoBand1.toStringAsFixed(2)} / '
            '${config.ppO2DecoBand2.toStringAsFixed(2)} / '
            '${config.ppO2DecoBand3.toStringAsFixed(2)} bar',
      ),
    );
  }
  if (config.maxO2DepthEnabled) {
    rows.add(
      PlanSlateSetting('O2 MOD', units.formatDepth(config.maxO2DepthMeters)),
    );
  }
  if (plan.mode == PlanMode.ccr) {
    rows.addAll([
      PlanSlateSetting(
        'CCR diluent MOD ppO2',
        '${config.ccrDiluentModPpO2.toStringAsFixed(2)} bar',
      ),
      PlanSlateSetting(
        'CCR setpoint low',
        '${config.setpointLowFor(plan).toStringAsFixed(2)} bar',
      ),
      PlanSlateSetting(
        'CCR setpoint high',
        '${config.setpointHighFor(plan).toStringAsFixed(2)} bar',
      ),
      PlanSlateSetting(
        'CCR setpoint switch',
        units.formatDepth(config.setpointSwitchDepthFor(plan)),
      ),
    ]);
  }
  if (plan.mode == PlanMode.scr || plan.mode == PlanMode.pscr) {
    rows.addAll([
      PlanSlateSetting(
        'SCR injection',
        units.formatRmv(config.scrInjectionRateLpm),
      ),
      PlanSlateSetting('SCR VO2', units.formatRmv(config.scrVo2Lpm)),
      PlanSlateSetting('pSCR VO2', units.formatRmv(config.pscrVo2Lpm)),
      PlanSlateSetting('pSCR ratio', '${config.pscrRatio.toStringAsFixed(0)}%'),
    ]);
  }
  return rows;
}
