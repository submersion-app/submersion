import 'dart:math' as math;

import 'package:submersion/core/buoyancy/buoyancy_twin.dart';
import 'package:submersion/core/buoyancy/twin_analyzer.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/data/services/buoyancy_twin_assembler.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/gear_tree.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';
import 'package:submersion/features/planner/domain/services/segment_rate_split.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/weight_planner/presentation/providers/weight_planner_providers.dart';

/// Interior-sample spacing (seconds) for constant-depth plan segments, so the
/// anchor detector has a sustained run to find at a stop, and for the computed
/// ascent, where it also sets how near the surface the last in-water sample is.
const int _kInteriorSampleSeconds = 30;

const _log = LoggerService('PlanBuoyancyTwinProvider');

/// Builds a square-ish profile from plan segments: one sample per boundary
/// plus an interior sample every [_kInteriorSampleSeconds] on constant-depth
/// segments (bottom, stops). Timestamps are cumulative and monotonic.
///
/// [computedAscent] continues the profile from the last authored depth as
/// `(depth, seconds)` waypoints, so it covers the same dive as the engine's end
/// pressures. They are sampled at that spacing throughout: the ascent then
/// reads as the diver getting shallower, and a computed stop as a run the
/// anchor detector can find.
List<TwinProfileSample> synthesizePlanProfile(
  List<PlanSegment> segments, {
  List<(double, int)> computedAscent = const [],
}) {
  final samples = <TwinProfileSample>[];
  if (segments.isEmpty) return samples;
  final legs = const SegmentChain().resolve(segments);
  samples.add(TwinProfileSample(timestamp: 0, depthM: legs.first.startDepth));
  var t = 0;
  for (final leg in legs) {
    // A zero- or negative-duration leg adds no time (the segment editor
    // defaults a blank/invalid duration field to 0). Emitting its end
    // boundary would duplicate the previous sample's timestamp and break the
    // monotonic invariant, so skip it.
    if (leg.durationSeconds <= 0) continue;
    final start = t;
    t += leg.durationSeconds;
    if (leg.phase.isFlat && leg.durationSeconds > _kInteriorSampleSeconds) {
      for (
        var s = start + _kInteriorSampleSeconds;
        s < t;
        s += _kInteriorSampleSeconds
      ) {
        samples.add(TwinProfileSample(timestamp: s, depthM: leg.startDepth));
      }
    }
    samples.add(TwinProfileSample(timestamp: t, depthM: leg.endDepth));
  }
  var depth = legs.last.endDepth;
  for (final (toDepth, seconds) in computedAscent) {
    if (seconds <= 0) continue;
    for (
      var s = _kInteriorSampleSeconds;
      s < seconds;
      s += _kInteriorSampleSeconds
    ) {
      samples.add(
        TwinProfileSample(
          timestamp: t + s,
          depthM: depth + (toDepth - depth) * s / seconds,
        ),
      );
    }
    t += seconds;
    depth = toDepth;
    samples.add(TwinProfileSample(timestamp: t, depthM: depth));
  }
  return samples;
}

/// [state]'s segments with each rate-split leg split into travel and hold,
/// as the engine flies them, so a quick plan has its flat bottom (#5183).
List<PlanSegment> _expandedSegments(
  DivePlanState state,
  PlanEngineConfig config,
) => expandRateSplitSegments(
  List<PlanSegment>.from(state.segments)
    ..sort((a, b) => a.order.compareTo(b.order)),
  divePlanFromState(state),
  descentRate: config.descentRate,
  ascentRate: config.ascentRate,
);

/// [outcome]'s computed ascent as `(depth, seconds)` waypoints, timed off its
/// stop arrivals: a stop's schedule line leaves out the travel into it.
List<(double, int)> _computedAscent(PlanOutcome outcome) {
  if (outcome.segmentOutcomes.isEmpty) return const [];
  final waypoints = <(double, int)>[];
  var end = outcome.segmentOutcomes.last.endRuntime;
  for (final stop in outcome.stops) {
    waypoints.add((stop.depthMeters, stop.arrivalRuntimeSeconds - end));
    waypoints.add((stop.depthMeters, stop.durationSeconds));
    end = stop.arrivalRuntimeSeconds + stop.durationSeconds;
  }
  waypoints.add((0, outcome.runtimeSeconds - end));
  return waypoints;
}

/// The pressure left in a cylinder, for the twin to weigh. The engine prices a
/// shortfall as a negative pressure (#3190), but an empty cylinder holds no gas
/// rather than less than none.
double? _endPressureBar(PlanTankUsage? usage) {
  final remaining = usage?.remainingPressure;
  return remaining == null ? null : math.max(remaining, 0.0);
}

/// Forward buoyancy twin for the plan being edited. Recomputes synchronously
/// on plan edits (plans have few segments; no isolate needed). Null when the
/// plan has no tanks or no resolvable lead, and when the twin or an input it
/// watches (the deco plan, the weight prediction) fails: the Gear & Weights
/// card hides a null twin, where a throw would replace the whole card with an
/// error box (issue #2060). The watches stay registered through a failure, so
/// the next plan edit retries.
final planBuoyancyTwinProvider = Provider<BuoyancyTwinOutcome?>((ref) {
  try {
    return _planBuoyancyTwin(ref);
  } catch (e, st) {
    _log.error('Plan buoyancy twin failed', error: e, stackTrace: st);
    return null;
  }
});

BuoyancyTwinOutcome? _planBuoyancyTwin(Ref ref) {
  final state = ref.watch(divePlanNotifierProvider);
  final model = ref.watch(weightCalibrationProvider).valueOrNull;
  final equipment = ref.watch(allEquipmentProvider).valueOrNull;
  final latestWeight = ref.watch(latestDiverWeightProvider).valueOrNull;
  final planOutcome = ref.watch(planOutcomeProvider);
  final prediction = ref.watch(planWeightPredictionProvider);

  if (model == null || equipment == null || state.tanks.isEmpty) return null;

  // Both branches are the same quantity: plannedWeightKg is only ever written
  // as a snapshot of prediction.totalKg (see plan_gear_weights_section), and
  // the prediction is a TOTAL trained on observations whose carriedKg now
  // includes ballast built into the rig (issue #1103). Do not add
  // EquipmentLead here -- gear lead is already inside this figure, and adding
  // it again would double-count every rig the model has seen.
  final lead = state.plannedWeightKg ?? prediction?.totalKg ?? 0.0;
  if (lead <= 0) return null;

  final itemsById = {for (final e in equipment) e.id: e};
  final items = <EquipmentItem>[
    for (final id in state.equipmentIds) ?itemsById[id],
  ];

  // The figures the plan canvas shows, computed ascent and loop draw included
  // (issue #4010). With nothing planned yet there is no end pressure to give,
  // and the twin falls back on its reserve convention rather than a full tank.
  final usageByTank = {
    if (state.segments.isNotEmpty)
      for (final usage in planOutcome.tankUsages) usage.tankId: usage,
  };
  final tanks = <TwinTankInput>[
    for (final t in state.tanks)
      TwinTankInput(
        id: t.id,
        // 'tank' is a stable key localized by the breakdown widget's
        // _termLabel (like 'suit'/'lead'), not a display string -- a hardcoded
        // 'Tank' would leak English on localized UIs. Real preset/user names
        // pass through untranslated, as intended.
        label: t.presetName ?? t.name ?? 'tank',
        presetName: t.presetName,
        volumeL: t.volume,
        workingPressureBar: t.workingPressure,
        material: t.material,
        o2Percent: t.gasMix.o2,
        hePercent: t.gasMix.he,
        startPressureBar: usageByTank[t.id]?.startPressure,
        endPressureBar: _endPressureBar(usageByTank[t.id]),
      ),
  ];

  // Same density precedence as the TwinInput environment below: a custom
  // salinity wins over the water type, so the rig's water term and the deco
  // environment never disagree about what the diver is floating in.
  final rig = BuoyancyTwinAssembler.composeRigTerms(
    items: items,
    tanks: tanks,
    model: model,
    waterType: state.waterType ?? WaterType.salt,
    salinityPpt: state.salinityPpt,
    bodyWeightKg: latestWeight?.weightKg,
    rolledUpIds: GearTree.rolledUpIds(state.fullGearProvenance),
  );

  // Some planned lead may be non-ditchable (e.g. backplate/trim). When the
  // planner carries a per-WeightType placement, count only the droppable
  // (belt + integrated) portion; otherwise assume all lead is droppable.
  //
  // PlacementPredictor builds that map by splitting the whole predicted total
  // across the diver's habitual placement fractions, which since #1103 are
  // learned from observations that include styled gear ballast. The gear's
  // ditchable share is therefore already inside this figure; adding
  // EquipmentLead.droppableKg on top would count it twice.
  final placement = state.plannedWeightPlacement;
  final droppableLead = placement == null
      ? lead
      : BuoyancyTwinAssembler.droppableLeadFromPlacement(placement);

  final input = TwinInput(
    profile: synthesizePlanProfile(
      _expandedSegments(state, ref.watch(resolvedPlanEngineConfigProvider)),
      computedAscent: _computedAscent(planOutcome),
    ),
    tanks: tanks,
    suit: rig.suit,
    staticTerms: rig.staticTerms,
    leadKg: lead,
    droppableLeadKg: droppableLead,
    environment: PlanEngine.environmentFor(divePlanFromState(state)),
    totalMassKg: rig.totalMassKg,
  );

  final wing = items
      .where((e) => e.type == EquipmentType.bcd && e.liftCapacityKg != null)
      .map((e) => e.liftCapacityKg)
      .firstOrNull;

  final result = runBuoyancyTwin(input);
  return BuoyancyTwinOutcome(
    result: result,
    outputs: TwinAnalyzer.analyze(result),
    wingLiftCapacityKg: wing,
  );
}
