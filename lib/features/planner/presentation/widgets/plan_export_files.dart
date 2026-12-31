import 'dart:convert';

import 'package:submersion/core/utils/switch_depth_format.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/features/planner/domain/entities/stored_series.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/data/services/plan_file_names.dart';
import 'package:submersion/features/planner/data/services/plan_slate_overhead.dart';
import 'package:submersion/features/planner/data/services/plan_slate_pdf_service.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/utils/hours_minutes.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_export_actions.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_issue_text.dart';
import 'package:submersion/features/planner/presentation/widgets/setpoint_label.dart';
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

// The editor labels include a minute suffix, but imported cycles can
// use seconds. Each PDF value carries its own unit.
String _airBreakLabel(String label) =>
    label.replaceFirst(RegExp(r'\s*[（(][^）)]*[）)]$'), '');

/// The slate's headings in the active locale. Read before the destination
/// sheet opens, since the export builds after it closes and must not reach
/// back into a context across that gap.
PlanSlateLabels planSlateLabels(AppLocalizations l10n) => PlanSlateLabels(
  gasName: (gas) => gas.localizedName(l10n),
  tankRoleName: (role, alsoBailout) => [
    role.localizedName(l10n),
    if (alsoBailout) l10n.enum_tankRole_bailout,
  ].join(' / '),
  settingLabels: {
    'gfLow': l10n.divePlanner_label_gfLow,
    'gfHigh': l10n.divePlanner_label_gfHigh,
    'workingPpO2': l10n.divePlanner_gasOptions_ppO2Bottom,
    'decoPpO2': l10n.divePlanner_gasOptions_ppO2Deco,
    'descentRate': l10n.plannerCanvas_rates_descent,
    'ascentRate': l10n.plannerCanvas_rates_ascent,
    'intermediateAscentRate': l10n.plannerCanvas_rates_intermediateAscent,
    'shallowAscentRate': l10n.plannerCanvas_rates_shallowAscent,
    'finalAscentRate': l10n.settings_decompression_rates_finalAscent,
    'lastStop': l10n.plannerCanvas_rates_lastStop,
    'gasSwitchStop': l10n.divePlanner_gasOptions_gasSwitchStopSeconds,
    'bottomRmv': l10n.divePlanner_gasOptions_sacBottom,
    'decoRmv': l10n.divePlanner_gasOptions_sacDeco,
    'stressedRmv': l10n.divePlanner_gasOptions_sacStressed,
    'stressedRmvFactor': l10n.divePlanner_gasOptions_sacStressedFactor,
    'problemSolving': l10n.divePlanner_gasOptions_problemSolvingMinutes,
    'deviationDepth': l10n.plannerCanvas_contingency_depthDelta,
    'deviationTime': l10n.plannerCanvas_contingency_timeDelta,
    'reservePressure': l10n.settings_conflict_field_reservePressure,
    'buddyFactor': l10n.diveLab_sheet_buddyFactor,
    'turnPressureRule': l10n.plannerCanvas_contingency_turnRule,
    'airBreaks': l10n.divePlanner_label_airBreaks,
    'airBreakO2': _airBreakLabel(l10n.divePlanner_label_airBreaksOnO2),
    'airBreakBreak': _airBreakLabel(l10n.divePlanner_label_airBreaksBreak),
    'gasModel': l10n.settings_units_gasModel,
    'cnsWarning': l10n.settings_conflict_field_cnsWarningThreshold,
    'o2Narcotic': l10n.divePlanner_gasOptions_o2Narcotic,
    'endLimit': l10n.settings_decompression_endLimit,
    'seconds': l10n.divePlanner_label_secondsUnit,
    'minutes': l10n.divePlanner_label_minutesUnit,
    'hypercapniaRmv': l10n.divePlanner_gasOptions_hypercapniaAmv,
    'hypercapnia': l10n.plannerCanvas_rmvPhase_hypercapnia,
    'duration': l10n.divePlanner_gasOptions_hypercapniaMinutes,
    'ascentStages': l10n.ccrAscentStages_title,
    'water': l10n.settings_units_waterType,
    'salinity': l10n.divePlanner_label_salinity,
    'altitude': l10n.settings_units_altitude,
    'surfaceInterval': l10n.plannerSeries_surfaceInterval,
    'decoPpO2Band1': l10n.divePlanner_gasOptions_ppO2DecoBand1,
    'decoPpO2Band2': l10n.divePlanner_gasOptions_ppO2DecoBand2,
    'decoPpO2Band3': l10n.divePlanner_gasOptions_ppO2DecoBand3,
    'o2Mod': l10n.divePlanner_gasOptions_maxO2DepthMeters,
    'ccrDiluentModPpO2': l10n.settings_conflict_field_ccrDiluentModPpO2,
    'ccrSetpointLow': l10n.plannerCanvas_ccr_setpointLow,
    'ccrSetpointHigh': l10n.plannerCanvas_ccr_setpointHigh,
    'ccrSetpointSwitch': l10n.plannerCanvas_ccr_switchDepth,
    'bottomSegment': l10n.plannerCanvas_ccr_switchDepthBottom,
    'switchReturn': l10n.diveLog_detail_sacSegments_phaseAscent,
    'scrInjection': l10n.plannerCanvas_scr_injectionRate,
    'scrVo2': l10n.plannerCanvas_scr_vo2,
    'pscrVo2': l10n.plannerCanvas_pscr_vo2,
    'pscrRatio': l10n.plannerCanvas_pscr_ratio,
    'off': l10n.divePlanner_label_off,
    'on': l10n.divePlanner_label_on,
    'yes': l10n.common_action_yes,
    'no': l10n.common_action_no,
    'gasModelIdeal': l10n.settings_units_gasModel_ideal,
    'gasModelReal': l10n.settings_units_gasModel_real,
    'saltWater': l10n.enum_waterType_salt,
    'freshWater': l10n.enum_waterType_fresh,
    'seaLevel': l10n.enum_altitudeGroup_seaLevel,
    'brackishWater': l10n.enum_waterType_brackish,
    'turnRuleOff': l10n.plannerCanvas_turnRule_none,
    'turnRuleAllUsable': l10n.plannerCanvas_turnRule_allUsable,
    'turnRuleHalves': l10n.plannerCanvas_turnRule_halves,
    'turnRuleThirds': l10n.plannerCanvas_turnRule_thirds,
    'turnRuleCustom': l10n.plannerCanvas_turnRule_custom,
  },
  runtimeTable: l10n.divePlanner_label_decoSchedule,
  contingencies: l10n.plannerCanvas_contingency_title,
  lostGasLabel: l10n.plannerCanvas_contingency_lostGas,
  rangeTable: l10n.plannerCanvas_range_title,
  rangeTableTts:
      '${l10n.plannerCanvas_range_title} (${l10n.divePlanner_label_tts}, '
      '${l10n.divePlanner_label_minutesUnit})',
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
  tts: (minutes) => '${l10n.divePlanner_label_tts} $minutes',
  maxPrefix: l10n.pdf_slateMax,
  noEligibleBailoutGas: l10n.plannerCanvas_issue_noEligibleBailoutGas,
  problemSolvingReading: l10n.plannerCanvas_gas_problemSolvingReading,
  bailoutTts: (minutes) =>
      planSlatePdfSafeMinuteMarks(l10n.plannerCanvas_bailout_tts(minutes)),
  requiredGas: l10n.plannerCanvas_bailoutInfo_requiredTerm,
  usableGas: l10n.plannerCanvas_bailoutInfo_usableTerm,
  bailoutInsufficient: l10n.plannerCanvas_bailout_insufficient,
  bailoutSchedule: l10n.plannerCanvas_bailout_schedule,
  decoZoneFrom: l10n.plannerCanvas_results_decoZoneFrom,
  issueText: (issue, units) => planIssueText(l10n, issue, units),
  setpointFlag: (value) => setpointFlagLabel(l10n, value),
  ppO2: l10n.diveLog_legend_label_ppO2,
  end: l10n.plannerCanvas_table_end,
  cylinders: l10n.divePlanner_label_tanks,
  planLabel: l10n.divePlanner_tab_plan,
  pressure: l10n.pdf_pressureUsed(l10n.setup_units_pressure),
  reserve: l10n.divePlanner_label_reserve,
  warning: l10n.enum_eventSeverity_warning,
  cylinderName: l10n.diveLog_bulkEdit_tankFieldName,
  cylinderRole: l10n.diveLog_tank_label_role,
  cylinderSize: l10n.settings_conflict_field_size,
  mean: l10n.diveLog_tooltip_mean,
  cylinderStart: l10n.diveLog_cylinders_figureStart('').trim(),
  cylinderUsed: l10n.diveLog_cylinders_figureUsed('').trim(),
  cylinderEnd: l10n.diveLog_cylinders_figureEnd('').trim(),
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

// Keep both Graphic and Printable PDFs in sync with relevant planner UI changes.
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
    schedule: results.outcome.schedule,
    settings: planSlateSettings(plan, resolved, units, labels),
    format: format,
  );
  return (
    bytes: bytes,
    fileName: planSlateFileName(state.name),
    mimeType: 'application/pdf',
  );
}

List<PlanSlateSetting> planSlateSettings(
  DivePlan plan,
  PlanEngineConfig config,
  UnitFormatter units,
  PlanSlateLabels labels,
) {
  String setting(String key, String fallback) =>
      labels.settingLabels[key] ?? fallback;
  String airBreakDuration(int seconds) => seconds % 60 == 0
      ? "${seconds ~/ 60} ${setting('minutes', 'min')}"
      : "$seconds ${setting('seconds', 's')}";
  String loopFlow(double rate) =>
      units.formatRmv(rate, decimals: units.loopFlowDecimals);
  final hypercapniaSeconds = config.hypercapniaSecondsFor(plan) ?? 0;
  final airBreaks = config.airBreaksFor(plan);
  final turnRule = config.turnPressureRuleFor(plan);
  final turn = switch (turnRule) {
    null => setting('off', 'Off'),
    TurnPressureRule.custom =>
      '${setting('turnRuleCustom', 'Custom')} '
          '(${((config.turnPressureFractionFor(plan) ?? 1 / 3) * 100).round()}%)',
    TurnPressureRule.off => setting('turnRuleOff', 'None'),
    TurnPressureRule.allUsable => setting('turnRuleAllUsable', 'All usable'),
    TurnPressureRule.halves => setting('turnRuleHalves', 'Halves'),
    TurnPressureRule.thirds => setting('turnRuleThirds', 'Thirds'),
  };

  final rows = <PlanSlateSetting>[
    PlanSlateSetting(
      '${setting('gfLow', 'GF low')} / ${setting('gfHigh', 'GF high')}',
      '${config.gfLow} / ${config.gfHigh}',
    ),
    PlanSlateSetting(
      setting('workingPpO2', 'Working ppO2'),
      '${config.ppO2Working.toStringAsFixed(2)} bar',
    ),
    // Bands replace the flat limit, as they do in the planner's own fields.
    for (final (key, fallback, limit)
        in config.ppO2DecoBandsEnabled
            ? [
                (
                  'decoPpO2Band1',
                  'Deco ppO2 up to 28% O2',
                  config.ppO2DecoBand1,
                ),
                ('decoPpO2Band2', 'Deco ppO2 28-45% O2', config.ppO2DecoBand2),
                ('decoPpO2Band3', 'Deco ppO2 45-99% O2', config.ppO2DecoBand3),
              ]
            : [('decoPpO2', 'Deco ppO2', config.ppO2Deco)])
      PlanSlateSetting(
        setting(key, fallback),
        '${limit.toStringAsFixed(2)} bar',
      ),
    PlanSlateSetting(
      setting('descentRate', 'Descent rate'),
      units.formatDepthRate(config.descentRate),
    ),
    PlanSlateSetting(
      setting('ascentRate', 'Ascent rate'),
      units.formatDepthRate(config.ascentRate),
    ),
    PlanSlateSetting(
      setting('intermediateAscentRate', 'Intermediate ascent rate'),
      units.formatDepthRate(config.intermediateAscentRate),
    ),
    PlanSlateSetting(
      setting('shallowAscentRate', 'Shallow ascent rate'),
      units.formatDepthRate(config.shallowAscentRate),
    ),
    PlanSlateSetting(
      setting('finalAscentRate', 'Final ascent rate'),
      units.formatDepthRate(config.finalAscentRate),
    ),
    PlanSlateSetting(
      setting('lastStop', 'Last stop'),
      units.formatDepth(config.lastStopDepth),
    ),
    PlanSlateSetting(
      setting('gasSwitchStop', 'Gas-switch stop'),
      '${config.gasSwitchStopSeconds} ${setting('seconds', 's')}',
    ),
    PlanSlateSetting(
      setting('bottomRmv', 'Bottom RMV'),
      units.formatRmv(config.sacBottom),
    ),
    PlanSlateSetting(
      setting('decoRmv', 'Deco RMV'),
      units.formatRmv(config.sacDeco),
    ),
    PlanSlateSetting(
      setting('stressedRmv', 'Stressed RMV'),
      units.formatRmv(config.sacStressedFor(plan)),
    ),
    PlanSlateSetting(
      setting('stressedRmvFactor', 'Stressed RMV factor'),
      '${config.sacStressedFactor.toStringAsFixed(1)}x',
    ),
    PlanSlateSetting(
      setting('problemSolving', 'Problem solving'),
      '${config.problemSolvingMinutes} min',
    ),
    PlanSlateSetting(
      setting('deviationDepth', 'Deviation depth'),
      units.formatDepth(config.deviationDepthDelta),
    ),
    PlanSlateSetting(
      setting('deviationTime', 'Deviation time'),
      '${config.deviationTimeMinutes} min',
    ),
    PlanSlateSetting(
      setting('reservePressure', 'Reserve pressure'),
      units.formatPressure(config.reservePressure),
    ),
    if (plan.mode == PlanMode.oc) ...[
      PlanSlateSetting(
        setting('buddyFactor', 'Buddy factor'),
        config.buddyFactor.toStringAsFixed(1),
      ),
      PlanSlateSetting(setting('turnPressureRule', 'Turn-pressure rule'), turn),
    ] else if (hypercapniaSeconds > 0) ...[
      PlanSlateSetting(
        setting('hypercapniaRmv', 'Hypercapnia RMV'),
        units.formatRmv(config.bailoutHypercapniaAmvFor(plan)),
      ),
      PlanSlateSetting(
        "${setting('hypercapnia', 'Hypercapnia')} - ${setting('duration', 'Duration')}",
        "${hypercapniaSeconds ~/ 60} ${setting('minutes', 'min')}",
      ),
    ],
    PlanSlateSetting(
      setting('airBreaks', 'Air breaks'),
      airBreaks == null
          ? setting('off', 'Off')
          : '${airBreakDuration(airBreaks.o2Seconds)} '
                '${setting('airBreakO2', 'O2')} / '
                '${airBreakDuration(airBreaks.breakSeconds)} '
                '${setting('airBreakBreak', 'break')}',
    ),
    PlanSlateSetting(
      setting('gasModel', 'Gas model'),
      config.gasModel == GasModel.ideal
          ? setting('gasModelIdeal', 'Ideal gas')
          : setting('gasModelReal', 'Real gas'),
    ),
    PlanSlateSetting(
      setting('cnsWarning', 'CNS warning'),
      '${config.cnsWarningThreshold}%',
    ),
    PlanSlateSetting(
      setting('o2Narcotic', 'O2 narcotic'),
      config.o2Narcotic ? setting('yes', 'Yes') : setting('no', 'No'),
    ),
    PlanSlateSetting(
      setting('endLimit', 'END limit'),
      units.formatDepth(config.endLimitMeters),
    ),
    // A custom salinity overrides the water type, which then says nothing.
    if (plan.salinityPpt case final salinity?)
      PlanSlateSetting(
        setting('salinity', 'Salinity'),
        '${salinity.toStringAsFixed(1)} ppt',
      )
    else
      PlanSlateSetting(setting('water', 'Water'), switch (plan.waterType) {
        WaterType.fresh => setting('freshWater', 'Fresh Water'),
        WaterType.brackish => setting('brackishWater', 'Brackish'),
        _ => setting('saltWater', 'Salt Water'),
      }),
    PlanSlateSetting(
      setting('altitude', 'Altitude'),
      plan.altitude == null
          ? setting('seaLevel', 'Sea level')
          : units.formatAltitude(plan.altitude),
    ),
    // The schedule only holds after this long at the surface.
    if (plan.surfaceInterval case final interval?)
      PlanSlateSetting(
        setting('surfaceInterval', 'Surface interval'),
        formatHoursMinutes(interval),
      ),
  ];

  if (config.maxO2DepthEnabled) {
    rows.add(
      PlanSlateSetting(
        setting('o2Mod', 'O2 MOD'),
        units.formatDepth(config.maxO2DepthMeters),
      ),
    );
  }
  if (plan.mode == PlanMode.ccr) {
    final bottomMode = plan.setpointSwitchAtBottom && !plan.setpointSwitchOff;
    final hold = bottomMode
        ? ccrSwitchHold(plan, config.resolvedFor(plan))
        : null;
    rows.addAll([
      PlanSlateSetting(
        setting('ccrDiluentModPpO2', 'CCR diluent MOD ppO2'),
        '${config.ccrDiluentModPpO2.toStringAsFixed(2)} bar',
      ),
      PlanSlateSetting(
        // The label names the unit, as it does in the editor.
        setting('ccrSetpointLow', 'CCR setpoint low (bar)'),
        config.setpointLowFor(plan).toStringAsFixed(2),
      ),
      PlanSlateSetting(
        setting('ccrSetpointHigh', 'CCR setpoint high (bar)'),
        config.setpointHighFor(plan).toStringAsFixed(2),
      ),
      PlanSlateSetting(
        setting('ccrSetpointSwitch', 'CCR setpoint switch'),
        bottomMode
            ? [
                setting('bottomSegment', 'At bottom segment'),
                if (hold != null)
                  '#${hold.order + 1} · ${formatSwitchDepth(units, hold.targetDepth)}',
              ].join(' ')
            : plan.setpointSwitchOff
            ? setting('off', 'Off')
            : units.formatDepth(config.setpointSwitchDepthFor(plan)),
      ),
      if (bottomMode)
        PlanSlateSetting(
          setting('switchReturn', 'Ascent'),
          formatSwitchDepth(units, config.setpointSwitchDepthFor(plan)),
        ),
      for (final stage in config.ascentSetpointStagesFor(plan))
        PlanSlateSetting(
          setting('ascentStages', 'Ascent setpoint switches'),
          '${units.formatDepth(stage.depthMeters)} / ${stage.setpointBar.toStringAsFixed(2)} bar',
        ),
    ]);
  }
  if (plan.mode == PlanMode.scr) {
    rows.addAll([
      PlanSlateSetting(
        setting('scrInjection', 'SCR injection'),
        loopFlow(config.scrInjectionRateLpm),
      ),
      PlanSlateSetting(
        setting('scrVo2', 'SCR VO2'),
        loopFlow(config.scrVo2Lpm),
      ),
    ]);
  } else if (plan.mode == PlanMode.pscr) {
    rows.addAll([
      PlanSlateSetting(
        setting('pscrVo2', 'pSCR VO2'),
        loopFlow(config.pscrVo2Lpm),
      ),
      PlanSlateSetting(
        setting('pscrRatio', 'pSCR ratio'),
        config.pscrRatio.toStringAsFixed(0),
      ),
    ]);
  }
  return rows;
}
