import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/agent_access/data/documents/document_dates.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart'
    show DivePlanState;
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/esot_issue.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/plan_series_calculator.dart';
import 'package:submersion/features/planner/domain/services/plan_state_outcome.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';

/// One dive of a `compute_plan` answer (issue #4203): what the planner
/// shows for [result], metric and unit-named as every document is. [plan]
/// is the dive as computed, [config] the diver's settings it was computed
/// with, and [inputs] what it was computed from: its plan fields in the
/// shape a `dive_plans` save takes, with `surface_interval_s` and
/// `carries_from_tank`, which only `compute_plan` takes.
Map<String, Object?> planResultDocument(
  SeriesDiveResult result, {
  required DivePlan plan,
  required PlanEngineConfig config,
  required Map<String, Object?> inputs,
}) {
  final outcome = result.outcome;
  // Tanks are named by place, as the inputs name them.
  final place = {for (final (i, t) in result.state.tanks.indexed) t.id: i};
  return {
    'schedule': [
      for (final line in scheduleLines(outcome.schedule)) _row(line, place),
    ],
    'stops': [
      for (final stop in outcome.stops)
        {
          'depth_m': stop.depthMeters,
          'duration_s': stop.durationSeconds,
          'air_break_s': stop.airBreakSeconds,
          'o2_fraction': _fraction(stop.gasFO2),
          'he_fraction': _fraction(stop.gasFHe),
          'tank': place[stop.tankId],
          'arrival_runtime_s': stop.arrivalRuntimeSeconds,
          'gas_switch_only': stop.isGasSwitchOnly,
        },
    ],
    'runtime_s': outcome.runtimeSeconds,
    'max_depth_m': outcome.maxDepth,
    // The engine writes -1 for a bottom already in deco; a client reads a
    // flag, not a sentinel.
    'ndl_at_bottom_s': outcome.ndlAtBottom < 0 ? null : outcome.ndlAtBottom,
    'in_deco_at_bottom': outcome.ndlAtBottom < 0,
    'tts_at_bottom_s': outcome.ttsAtBottom,
    'tank_usage': [
      for (final usage in outcome.tankUsages)
        {
          'tank': place[usage.tankId],
          'litres_used': _round(usage.litersUsed, 1),
          // A carried tank starts at the unrounded remainder of the last.
          'start_pressure_bar': _maybeRound(usage.startPressure, 1),
          'remaining_pressure_bar': _maybeRound(usage.remainingPressure, 1),
          'percent_used': _round(usage.percentUsed, 1),
          'reserve_broken': usage.reserveViolation,
          'turn_pressure_bar': _maybeRound(usage.turnPressureBar, 1),
          'turn_pressure_missing': usage.turnPressureGap?.name,
          'min_gas_bar': _maybeRound(usage.minGasBar, 1),
          'min_gas_missing': usage.minGasGap?.name,
          // Minimum gas is checked against the cylinder as the diver leaves
          // the bottom: under min_gas_ascent_bar is critical, between it and
          // min_gas_bar a warning (#4475).
          'min_gas_ascent_bar': _maybeRound(usage.minGasAscentBar, 1),
          'bottom_end_pressure_bar': _maybeRound(usage.bottomEndPressure, 1),
          // Held back for problem_solving_minutes at the deepest point; not
          // part of litres_used (#4475).
          'problem_solving_litres': _round(usage.problemSolvingLiters, 1),
        },
    ],
    'cns_end_percent': _round(outcome.cnsEnd, 1),
    'otu_total': _round(outcome.otuTotal, 1),
    ..._esot(result),
    'issues': [for (final issue in outcome.issues) _issue(issue, place)],
    'carried_in': _carriedIn(result, config: config),
    'effective_settings': effectiveSettings(plan, config),
    'resolved_inputs': inputs,
  };
}

Map<String, Object?> _row(ScheduleLine line, Map<String, int> place) {
  final row = line.row;
  return {
    'kind': row.kind.name,
    'depth_m': row.depthMeters,
    'duration_s': row.durationSeconds,
    'runtime_s': row.runtimeSeconds,
    'duration_min': line.durationMinutes,
    'runtime_min': line.runtimeMinutes,
    'o2_fraction': _fraction(row.gasFO2),
    'he_fraction': _fraction(row.gasFHe),
    'tank': place[row.tankId],
    'gas_switch': row.gasSwitch,
    'setpoint_change': row.setpointChange,
    'air_break_s': row.airBreakSeconds,
    'ppo2_bar': _round(row.ppO2, 2),
    'ppo2_peak_bar': _round(row.peakPpO2, 2),
    'end_m': _round(row.endMeters, 1),
    // Travel from the stop before, which has no row of its own: the row's
    // whole minutes cover it, its duration_s does not.
    if (row.kind == PlanScheduleRowKind.stop)
      'folded_travel': [
        for (final leg in row.foldedTravel)
          {
            'from_depth_m': leg.fromDepthMeters,
            'to_depth_m': leg.toDepthMeters,
            'duration_s': leg.seconds,
            'tank': place[leg.tankId],
          },
      ],
  };
}

Map<String, Object?> _issue(PlanIssue issue, Map<String, int> place) => {
  'type': issue.type.name,
  'severity': issue.severity.name,
  'message': issue.message,
  'at_runtime_s': issue.atRuntime,
  'at_depth_m': issue.atDepth,
  'tank': place[issue.tankId],
  'value': issue.value,
  'threshold': issue.threshold,
};

/// ESOT (DMAC 35, #5254): the dose at the surface with what was carried in,
/// that carry, the cap for the dive's day in its run of diving days, and the
/// run's counted days against what its highest day allows.
Map<String, Object?> _esot(SeriesDiveResult result) {
  final state = result.state;
  final total = result.outcome.esotTotal;
  final run = esotRunWithDive(
    before: state.initialEsotRun,
    start: state.startDateTime,
    airOnly: esotAirOnly(state.mode, state.tanks),
    endDose: total,
    rebreather: state.mode != PlanMode.oc,
    runtimeSeconds: result.outcome.runtimeSeconds,
  );
  return {
    'esot_total': _round(total, 1),
    'esot_start': _round(state.initialEsot?.dose ?? 0, 1),
    'esot_day_cap': run.dayCap,
    'esot_run': {'days': run.days, 'allowed': run.allowedDays},
  };
}

/// What a dive started with from the dives before it, or null for a dive
/// that started fresh. [config] is the diver's, for the gradient factors
/// the engine seeds the dive's tissues with.
Map<String, Object?>? _carriedIn(
  SeriesDiveResult result, {
  required PlanEngineConfig config,
}) {
  final state = result.state;
  final tissues = state.initialTissueState != null;
  final cns = state.initialCns ?? 0;
  final otu = state.initialOtu ?? 0;
  if (!tissues && cns == 0 && otu == 0 && state.surfaceInterval == null) {
    return null;
  }
  return {
    'start_date_time': state.startDateTime == null
        ? null
        : wallClock(asWallClockUtc(state.startDateTime!)),
    'surface_interval_s': state.surfaceInterval?.inSeconds,
    'tissues_loaded': tissues,
    'tissue_loading': tissues ? _tissueLoading(state, config: config) : null,
    'cns_percent': _round(cns, 1),
    'otu': _round(otu, 1),
  };
}

/// How loaded the dive's tissues are as it starts: what the dives before
/// left, off-gassed over the surface interval, the state the engine begins
/// the dive from. Ranked as the app's tissue card ranks compartments, by
/// percent of the surface M-value; surface_gf_percent is how near the most
/// supersaturated compartment is to its M-value at the dive's own surface
/// pressure (100 = at it, 0 or less = no supersaturation).
Map<String, Object?>? _tissueLoading(
  DivePlanState state, {
  required PlanEngineConfig config,
}) {
  final seed = startStateForPlan(state, config: config);
  if (seed is! BuhlmannState || seed.compartments.isEmpty) return null;
  final compartments = seed.compartments;
  final surface = environmentForPlan(state).surfacePressureBar;
  final leading = compartments.reduce(
    (a, b) => a.percentLoading >= b.percentLoading ? a : b,
  );
  final surfaceGf = compartments
      .map((c) => c.gradientFactor(surface))
      .reduce((a, b) => a > b ? a : b);
  return {
    'leading_compartment': leading.compartmentNumber,
    'leading_loading_percent': _round(leading.percentLoading, 1),
    'surface_gf_percent': _round(surfaceGf * 100, 1),
    'compartments': [
      for (final c in compartments)
        {
          'compartment': c.compartmentNumber,
          'half_time_n2_min': c.halfTimeN2,
          'n2_bar': _round(c.currentPN2, 3),
          'he_bar': _round(c.currentPHe, 3),
          'loading_percent': _round(c.percentLoading, 1),
        },
    ],
  };
}

/// Each setting [plan] was computed with, by the key a plan sets it with
/// where it can: its value, and whether it came from the plan, the
/// diver's Settings ([config]), or the planner's default.
Map<String, Object?> effectiveSettings(DivePlan plan, PlanEngineConfig config) {
  Map<String, Object?> own(Object? planValue, Object settingsValue) => {
    'value': planValue ?? settingsValue,
    'source': planValue == null ? 'settings' : 'plan',
  };
  Map<String, Object?> fromSettings(Object? value) => {
    'value': value,
    'source': 'settings',
  };
  String bailoutSource(int? planPair, int? settingsPair, int? planGf) =>
      planPair != null || (settingsPair == null && planGf != null)
      ? 'plan'
      : 'settings';
  // The deco layers a plan of its own never sets here, as Settings have
  // them once merged, and the air breaks that add schedule rows.
  final resolved = config.resolvedFor(plan);
  final breaks = config.airBreaksFor(plan);
  final bailoutGf = resolved.bailoutGf;
  // A side held to another value (heldBailoutGf) has that value's source.
  final normalLowSource = plan.gfLow == null ? 'settings' : 'plan';
  final askedLow = resolved.bailoutGfLow ?? resolved.gfLow;
  final askedHigh = resolved.bailoutGfHigh ?? resolved.gfHigh;
  final bailoutHighSource = bailoutGf.high > askedHigh
      ? normalLowSource
      : bailoutSource(plan.bailoutGfHigh, config.bailoutGfHigh, plan.gfHigh);
  final bailoutLowSource = switch (askedLow.compareTo(bailoutGf.low)) {
    > 0 => bailoutHighSource,
    < 0 => normalLowSource,
    _ => bailoutSource(plan.bailoutGfLow, config.bailoutGfLow, plan.gfLow),
  };
  return {
    'gf_low': own(plan.gfLow, config.gfLow),
    'gf_high': own(plan.gfHigh, config.gfHigh),
    'descent_rate_m_min': own(plan.descentRate, config.descentRate),
    'ascent_rate_m_min': own(plan.ascentRate, config.ascentRate),
    'intermediate_ascent_rate_m_min': own(
      plan.intermediateAscentRate,
      config.intermediateAscentRate,
    ),
    'shallow_ascent_rate_m_min': own(
      plan.shallowAscentRate,
      config.shallowAscentRate,
    ),
    'final_ascent_rate_m_min': own(
      plan.finalAscentRate,
      config.finalAscentRate,
    ),
    'last_stop_depth_m': own(plan.lastStopDepth, config.lastStopDepth),
    'gas_switch_stop_s': own(
      plan.gasSwitchStopSeconds,
      config.gasSwitchStopSeconds,
    ),
    'sac_bottom_l_min': own(plan.sacBottom, config.sacBottom),
    'sac_deco_l_min': own(plan.sacDeco, config.sacDeco),
    // The problem-solving allowance: problem_solving_minutes at the deepest
    // point on the stressed SAC, x sac_factor on an open-circuit plan only
    // (#5628), reported as tank_usage's
    // problem_solving_litres and not included in litres_used (#4475).
    'sac_factor': own(plan.sacFactor, config.buddyFactor),
    'problem_solving_minutes': own(
      plan.problemSolvingMinutes,
      config.problemSolvingMinutes,
    ),
    'reserve_pressure_bar': own(plan.reservePressure, config.reservePressure),
    'ppo2_bottom_bar': own(plan.ppO2Bottom, config.ppO2Working),
    'ppo2_deco_bar': own(plan.ppO2Deco, config.ppO2Deco),
    // Deco ppO2 by the gas's O2: up to 28%, to 45%, and above 45%. Null
    // when off, ppo2_deco_bar then governing every deco gas.
    'ppo2_deco_bands_bar': fromSettings(
      resolved.ppO2DecoBandsEnabled
          ? [
              resolved.ppO2DecoBand1,
              resolved.ppO2DecoBand2,
              resolved.ppO2DecoBand3,
            ]
          : null,
    ),
    'max_o2_depth_m': fromSettings(
      resolved.maxO2DepthEnabled ? resolved.maxO2DepthMeters : null,
    ),
    'air_breaks': fromSettings(
      breaks == null
          ? null
          : {'o2_s': breaks.o2Seconds, 'break_s': breaks.breakSeconds},
    ),
    'o2_narcotic': own(plan.o2Narcotic, config.o2Narcotic),
    // What tank_usage's turn_pressure_bar and min_gas_bar are worked from.
    'turn_pressure_rule': fromSettings(config.turnPressureRuleFor(plan)?.name),
    'turn_pressure_fraction': fromSettings(
      config.turnPressureFractionFor(plan),
    ),
    'sac_stressed_l_min': fromSettings(
      _round(resolved.sacStressedFor(plan), 2),
    ),
    // The single-day OTU cap otuHigh issues check; a run of days is also held
    // to the REPEX total for its length. No Setting holds it.
    'otu_limit': {'value': config.otuLimit, 'source': 'default'},
    // The pair a loop plan's open-circuit bailout is calculated with, as the
    // solver uses it: a field left unset follows Settings, which may follow
    // the plan's own GF in turn (issue #5924).
    if (plan.mode != PlanMode.oc) ...{
      'bailout_gf_low': {'value': bailoutGf.low, 'source': bailoutLowSource},
      'bailout_gf_high': {'value': bailoutGf.high, 'source': bailoutHighSource},
    },
    // A loop's own: the setpoints it breathes, and a pSCR's bypass ratio.
    if (plan.mode == PlanMode.ccr) ...{
      'setpoint_low_bar': {
        'value': resolved.setpointLowFor(plan),
        'source': plan.setpointLow == null ? 'settings' : 'plan',
      },
      // With the switch Off the loop never reaches its high setpoint, so
      // the one breathed at depth is the low (as the planned log entry
      // records it).
      'setpoint_high_bar': plan.setpointSwitchOff
          ? {'value': resolved.setpointLowFor(plan), 'source': 'plan'}
          : {
              'value': resolved.setpointHighFor(plan),
              'source': plan.setpointHigh == null ? 'settings' : 'plan',
            },
      // Null when the plan turns the switch off: the low setpoint holds
      // throughout (issue #3793).
      'setpoint_switch_depth_m': plan.setpointSwitchOff
          ? {'value': null, 'source': 'plan'}
          : own(plan.setpointSwitchDepth, resolved.ccrSetpointSwitchDepth),
      // The setpoints the loop rises to on the ascent, deepest first: from
      // each depth up until the next takes over (issue #5923).
      'ascent_setpoint_stages': {
        'value': [
          for (final stage in resolved.ascentSetpointStagesFor(plan))
            {'depth_m': stage.depthMeters, 'setpoint_bar': stage.setpointBar},
        ],
        'source': plan.ascentSetpointStages == null ? 'settings' : 'plan',
      },
    },
    // A constant mass flow loop's injection rate and VO2 (issue #4660).
    if (plan.mode == PlanMode.scr) ...{
      'scr_injection_rate_l_min': own(
        plan.scrInjectionRate,
        config.scrInjectionRateLpm,
      ),
      'scr_vo2_l_min': own(plan.scrVo2, config.scrVo2Lpm),
    },
    if (plan.mode == PlanMode.pscr) ...{
      'pscr_ratio': fromSettings(config.pscrRatio),
      'pscr_vo2_l_min': own(plan.pscrVo2, config.pscrVo2Lpm),
    },
    'end_limit_m': fromSettings(config.endLimitMeters),
    'cns_warning_percent': fromSettings(config.cnsWarningThreshold),
    'gas_model': fromSettings(config.gasModel.name),
    'cns_method': fromSettings(config.cnsMethod.name),
    'water_type': {
      'value': (plan.waterType?.name) ?? 'salt',
      'source': plan.waterType == null ? 'default' : 'plan',
    },
    // A salinity of the plan's own overrides the water type; null when the
    // water type governs.
    'salinity_ppt': {
      'value': plan.salinityPpt,
      'source': plan.salinityPpt == null ? 'default' : 'plan',
    },
    'altitude_m': {
      'value': plan.altitude ?? 0,
      'source': plan.altitude == null ? 'default' : 'plan',
    },
  };
}

/// A gas fraction to four places.
double _fraction(double fraction) => _round(fraction, 4);

double _round(double value, int places) =>
    double.parse(value.toStringAsFixed(places));

double? _maybeRound(double? value, int places) =>
    value == null ? null : _round(value, places);
