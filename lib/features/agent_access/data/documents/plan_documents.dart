import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/agent_access/data/documents/dive_document.dart';
import 'package:submersion/features/agent_access/data/documents/document_dates.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/entities/plan_log_state.dart';
import 'package:submersion/features/planner/domain/entities/mission/dpv_mission.dart';
import 'package:submersion/features/planner/domain/entities/stored_series.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';

/// The agent-facing document for a saved repetitive series (issue #3565):
/// its dives in order, each a dive plan read on its own, with its own name
/// and which tank of the dive before each of its tanks carries from. What a
/// dive carries in is worked out by the planner, never stored.
///
/// [logged] holds whether each of the dives' entries in the log is still
/// only planned, by dive id, which says where each dive stands there (see
/// [planLogFields]).
Map<String, Object?> divePlanSeriesDocument(
  StoredSeries s, {
  required Map<String, bool> logged,
}) => {
  'id': s.id,
  'name': s.name,
  'diver_id': s.diverId,
  'followed_dive_id': s.followedDiveId,
  'dives': [
    for (final (index, dive) in s.dives.indexed)
      {
        'index': index,
        'plan_id': dive.plan.id,
        'name': dive.name,
        'surface_interval_s': dive.plan.surfaceInterval?.inSeconds,
        'carries_from_tank': dive.sourceTankIds,
        'pinned_tank_ids': dive.pinnedTankIds.toList(),
        ...planLogFields(dive.plan, logged),
      },
  ],
};

/// The agent-facing document for a dive plan: its settings, then its tanks,
/// segments, gear and any scooter mission, which a plan always carries.
/// [logged] is as for [divePlanSeriesDocument].
Map<String, Object?> divePlanDocument(
  DivePlan p, {
  required Map<String, bool> logged,
}) => {
  'id': p.id,
  'name': p.name,
  'notes': p.notes,
  'site_id': p.siteId,
  'mode': p.mode.name,
  // The planner holds this as a local DateTime whose digits are the wall clock.
  'start_date_time': p.startDateTime == null
      ? null
      : wallClock(asWallClockUtc(p.startDateTime!)),
  'source_dive_id': p.sourceDiveId,
  ...planLogFields(p, logged),
  'altitude_m': p.altitude,
  'water_type': p.waterType?.name,
  'salinity_ppt': p.salinityPpt,
  'surface_interval_s': p.surfaceInterval?.inSeconds,
  'gf_low': p.gfLow,
  'gf_high': p.gfHigh,
  // The open-circuit bailout's own; null follows the diver's Settings (#5924).
  'bailout_gf_low': p.bailoutGfLow,
  'bailout_gf_high': p.bailoutGfHigh,
  'descent_rate_m_min': p.descentRate,
  'ascent_rate_m_min': p.ascentRate,
  'intermediate_ascent_rate_m_min': p.intermediateAscentRate,
  'shallow_ascent_rate_m_min': p.shallowAscentRate,
  'final_ascent_rate_m_min': p.finalAscentRate,
  'last_stop_depth_m': p.lastStopDepth,
  'gas_switch_stop_s': p.gasSwitchStopSeconds,
  'stop_minimums_s': {
    for (final e in p.stopMinimums.entries) '${e.key}': e.value,
  },
  'sac_bottom_l_min': p.sacBottom,
  'sac_deco_l_min': p.sacDeco,
  'sac_stressed_l_min': p.sacStressed,
  'sac_factor': p.sacFactor,
  'reserve_pressure_bar': p.reservePressure,
  'problem_solving_minutes': p.problemSolvingMinutes,
  'ppo2_bottom_bar': p.ppO2Bottom,
  'ppo2_deco_bar': p.ppO2Deco,
  'ppo2_deco_band1_bar': p.ppO2DecoBand1,
  'ppo2_deco_band2_bar': p.ppO2DecoBand2,
  'ppo2_deco_band3_bar': p.ppO2DecoBand3,
  'max_o2_depth_m': p.maxO2DepthMeters,
  'hypercapnia_amv_l_min': p.hypercapniaAmv,
  'hypercapnia_minutes': p.hypercapniaMinutes,
  'best_mix_end_m': p.bestMixEndMeters,
  'o2_narcotic': p.o2Narcotic,
  'start_cns_percent': p.startCns,
  'start_otu': p.startOtu,
  'setpoint_low_bar': p.setpointLow,
  'setpoint_high_bar': p.setpointHigh,
  'setpoint_switch_depth_m': p.setpointSwitchDepth,
  'setpoint_switch_off': p.setpointSwitchOff,
  // Null follows the diver's Settings; an empty list turns them off (#5923).
  'ascent_setpoint_stages': p.ascentSetpointStages == null
      ? null
      : [
          for (final stage in p.ascentSetpointStages!)
            {'depth_m': stage.depthMeters, 'setpoint_bar': stage.setpointBar},
        ],
  // Null follows the diver's Settings default (issue #4660).
  'scr_injection_rate_l_min': p.scrInjectionRate,
  'scr_vo2_l_min': p.scrVo2,
  'pscr_vo2_l_min': p.pscrVo2,
  'deviation_depth_delta_m': p.deviationDepthDelta,
  'deviation_time_minutes': p.deviationTimeMinutes,
  'turn_pressure_rule': p.turnPressureRule?.name,
  'turn_pressure_fraction': p.turnPressureFraction,
  'planned_weight_kg': p.plannedWeightKg,
  'planned_weight_placement_kg': p.plannedWeightPlacement,
  'equipment_ids': p.equipmentIds,
  'tanks': [for (final t in p.tanks) diveTankDocument(t)],
  // The diver's own segments only: an overhead plan's returns and exit are a
  // cache the planner regenerates, and a write that echoed them back would
  // make them part of the way in (issue #5534).
  'segments': [
    for (final s in withoutOverheadSegments(p.segments)) _segmentDocument(s),
  ],
  'mission': p.mission == null ? null : _missionDocument(p.mission!),
};

/// Where [plan]'s dive stands in the log (issue #4203), from [logged],
/// whether each entry there is still only planned, by dive id: `log_state`,
/// and `linked_dive_id`, the entry it names. A link to a dive no longer in
/// the log, deleted on another device since, names nothing: the dive reads
/// as only planned, with no link. A write compares against the stored link
/// instead (see `DivePlanWrites.stored`), so such a link can be cleared.
Map<String, Object?> planLogFields(DivePlan plan, Map<String, bool> logged) {
  final linked = plan.linkedDiveId;
  final isPlanned = linked == null ? null : logged[linked];
  return {
    'linked_dive_id': isPlanned == null ? null : linked,
    'log_state': PlanLogState.ofPlannedFlag(isPlanned).wireName,
  };
}

/// The dive ids [plans] link, to read their entries for [planLogFields].
Set<String> linkedDiveIds(Iterable<DivePlan> plans) => {
  for (final plan in plans) ?plan.linkedDiveId,
};

Map<String, Object?> _segmentDocument(PlanSegment s) => {
  'id': s.id,
  'order': s.order,
  'target_depth_m': s.targetDepth,
  'duration_s': s.durationSeconds,
  'tank_id': s.tankId,
  'o2_fraction': s.gasMix.o2 / 100,
  'he_fraction': s.gasMix.he / 100,
  'setpoint_bar': s.setpointBar,
  'mode_override': s.diveModeOverride?.name,
  'split_at_configured_rate': s.splitAtConfiguredRate,
};

Map<String, Object?> _missionDocument(DpvMission m) => {
  'environment': m.environment.name,
  'battery_reserve_fraction': m.batteryReserveFraction,
  'walk_speed_m_s': m.walkSpeedMps,
  'surface_swim_limit_m': m.surfaceSwimLimitM,
  'legs': [
    for (final leg in m.legs)
      {
        'id': leg.id,
        'order': leg.order,
        'label': leg.label,
        'distance_m': leg.distanceM,
        'depth_m': leg.depthM,
        'heading_deg': leg.headingDeg,
      },
  ],
  'team': [
    for (final member in m.team)
      {
        'id': member.id,
        'order': member.order,
        'display_name': member.displayName,
        'buddy_id': member.buddyId,
        'diver_id': member.diverId,
        'sac_bottom_l_min': member.sacBottom,
        'swim_speed_m_s': member.swimSpeedMps,
      },
  ],
};
