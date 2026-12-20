import 'dart:math' as math;

import 'package:collection/collection.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/max_operating_depth.dart';
import 'package:submersion/core/profile/surfacing_pressure.dart';
import 'package:submersion/core/profile/tank_pressure_glitches.dart';
import 'package:submersion/features/data_quality/domain/detectors/cylinder_left_check.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/quality_thresholds.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_breath_starts.dart';
import 'package:submersion/features/dive_log/domain/services/gas_switch_time_suggestions.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';

/// A moment the cylinder pressures say the diver started breathing a
/// cylinder, as stored in a missing-switch finding's params (issue #165).
///
/// [tankPosition] is the cylinder's 0-based index in dive order, as the
/// transmitter role finding stores it; its text adds one for the number the
/// switch editor and the cylinders card show.
typedef MissedSwitch = ({
  String tankId,
  int tankPosition,
  int t,
  double depth,
  double o2Percent,
  double hePercent,
});

/// A start deeper than its gas's MOD, with that MOD in meters.
typedef DeepStart = ({MissedSwitch start, double modMeters});

/// The switches a dive's cylinder pressures show although no computer
/// logged one: [addable] are safe to write as gas switches, [deep] started
/// deeper than their gas's MOD and are only reported. [unplaced] is a
/// cylinder breathed again after a pause on a dive with more than two
/// cylinders: another was breathed in between and the pressures cannot say
/// which, so nothing is [addable]. [startingTankId] is the cylinder the
/// pressures show the dive began on ([cylinderBreathedFromStart]), or null
/// when they do not say.
typedef MissedSwitches = ({
  List<MissedSwitch> addable,
  List<DeepStart> deep,
  MissedSwitch? unplaced,
  String? startingTankId,
});

const MissedSwitches _none = (
  addable: <MissedSwitch>[],
  deep: <DeepStart>[],
  unplaced: null,
  startingTankId: null,
);

/// The gas switches [ctx]'s recorded cylinder pressures show on an
/// open-circuit dive that logged none (issue #165), by
/// [inferredGasSwitches]. A rebreather dive, and a dive whose empty switch
/// list the diver left that way in the editor, show none.
MissedSwitches missedGasSwitches(DiveQualityContext ctx) {
  if (ctx.gasSwitches.isNotEmpty) return _none;
  if (ctx.dive.gasSwitchesEdited) return _none;
  if (ctx.dive.diveMode != DiveMode.oc) return _none;
  // Every start on a mix no gas can have (3200% O2 from an older import)
  // would read as deeper than its MOD; the impossible gas mix finding names
  // it instead (issue #4714). Unlike the gas/MOD check, which skips only the
  // time such a mix is breathed, this waits for the whole dive: the
  // inference follows the cylinders in turn, and a switch onto one whose mix
  // is unknown can neither be checked against its MOD nor stepped over.
  if (!breathingTanks(ctx.tanks).every((t) => t.gasMix.isPossible)) {
    return _none;
  }
  return inferredGasSwitches(
    tanks: ctx.tanks,
    pressuresByTankId: ctx.pressuresByTankId,
    samples: ctx.primarySamples,
    ppO2MaxBar: ctx.ppO2MaxBar,
    environment: ctx.dive.environment,
  );
}

/// The gas switches the recorded cylinder pressures of an open-circuit dive
/// show, from its [tanks], their readings in [pressuresByTankId] and its
/// depth [samples] in time order, ignoring any switch the dive logged.
///
/// Each cylinder's turns come from [cylinderBreathTurns], the detector the
/// switch editor's time chips use (#4089). The dive starts on the cylinder
/// the pressures show it began on ([cylinderBreathedFromStart]), else on the
/// one the gas timeline starts on ([startingTankOf]: the back gas, else the
/// first in dive order), so a turn is a switch only when it moves the diver
/// off the cylinder in use. Where the pressures name a different start than
/// the timeline's, a switch to it at the first sample comes first
/// (issue #4335). A switch is only placed inside the profile,
/// where it has a depth. A cylinder
/// that feeds a rebreather loop drains whatever the diver breathes and is
/// left out. A turn deeper than its gas's MOD (with the switch-depth check's
/// tolerance) is never offered as a switch, and leaves the cylinder in use
/// unchanged.
///
/// A start follows a hold, so a start on the cylinder in use means the
/// diver left it for another one when its breathing before stopped: on a
/// two-cylinder dive, the other one, and the return is a switch too. With
/// more cylinders the pressures cannot say which, and no switch is offered,
/// though every start deeper than its gas's MOD is still named.
/// A cylinder that held from its first reading was never breathed before,
/// so its start on the first cylinder adds nothing. On a two-cylinder dive
/// the cylinder in use last, left for good while the diver stayed in the
/// water for a hold's length, hands over to the other one as well. Both of
/// these read a pause in the cylinder's fall as the diver leaving it, so
/// both need [cylinderLeftBetween] to agree: a large cylinder breathed at a
/// shallow stop can fall too slowly to read as falling.
MissedSwitches inferredGasSwitches({
  required List<DiveTank> tanks,
  required Map<String, List<QualityPressureSample>> pressuresByTankId,
  required List<QualitySample> samples,
  required double ppO2MaxBar,
  DiveEnvironment? environment,
}) {
  if (samples.isEmpty) return _none;

  final ordered = [...tanks]..sort((a, b) => a.order.compareTo(b.order));
  // Every cylinder the diver could breathe from, with readings or not: the
  // two-cylinder rules below count the dive's cylinders, not its
  // transmitters.
  final openCircuit = [
    for (final tank in ordered)
      if (hasBreathingStarts(tank)) tank,
  ];
  if (openCircuit.length < 2) return _none;

  final positionById = {
    for (var i = 0; i < ordered.length; i++) ordered[i].id: i,
  };
  final firstSampleT = samples.first.t;
  final lastSampleT = samples.last.t;
  bool inProfile(int t) => t >= firstSampleT && t <= lastSampleT;
  final readingsById = {
    for (final tank in openCircuit)
      tank.id: <PressureReading>[
        for (final p in pressuresByTankId[tank.id] ?? const [])
          (t: p.t, bar: p.bar),
      ],
  };
  final turnsById = {
    for (final MapEntry(:key, :value) in readingsById.entries)
      key: cylinderBreathTurns(value),
  };
  // Whether the pause in [tankId]'s fall from [from] to [to] was the diver
  // leaving it, not breathing it more slowly.
  final cleanedById = <String, List<PressureReading>>{};
  bool wasLeft(String tankId, int from, int to) {
    final series = cleanedById.putIfAbsent(
      tankId,
      () => withoutPressureGlitches(readingsInTimeOrder(readingsById[tankId]!)),
    );
    return series.isNotEmpty &&
        cylinderLeftBetween(
          series: series,
          samples: samples,
          from: from,
          to: math.min(to, series.last.t),
          environment: environment,
        );
  }

  // Ties go to dive order, so two cylinders starting on one second give the
  // same suggestion on every scan (List.sort is not stable).
  final turns =
      <({DiveTank tank, int t, int? previousEnd})>[
        for (final tank in openCircuit)
          for (final turn in turnsById[tank.id]!.starts)
            if (inProfile(turn.t))
              (tank: tank, t: turn.t, previousEnd: turn.previousEnd),
      ]..sort((a, b) {
        final byTime = a.t.compareTo(b.t);
        return byTime != 0
            ? byTime
            : positionById[a.tank.id]!.compareTo(positionById[b.tank.id]!);
      });

  MissedSwitch startOf(DiveTank tank, int t) => (
    tankId: tank.id,
    tankPosition: positionById[tank.id]!,
    t: t,
    depth: qualityDepthAt(samples, t),
    o2Percent: tank.gasMix.o2,
    hePercent: tank.gasMix.he,
  );

  final addable = <MissedSwitch>[];
  final deep = <DeepStart>[];
  final timelineStart = startingTankOf(
    tanks: ordered,
    switches: const [],
    diveStart: firstSampleT,
  )!.id;
  // Only onto a mix no richer than the timeline's: a bottle cooling from its
  // first reading falls like one being breathed, and must never take a dive
  // onto its richer gas at the surface. A leaner cylinder breathed from the
  // start is the bottom gas even when a stage carries the back gas role
  // (issue #5611); left on the stage, the dive would gain a switch onto
  // the bottom gas in its middle.
  final timelineMix = ordered.firstWhere((t) => t.id == timelineStart).gasMix;
  final pressureStart = switch (cylinderBreathedFromStart(
    cylinderIds: [for (final tank in openCircuit) tank.id],
    turnsById: turnsById,
    diveStart: firstSampleT,
  )) {
    final id?
        when _noRicherThan(
          openCircuit.firstWhere((t) => t.id == id).gasMix,
          timelineMix,
        ) =>
      id,
    _ => null,
  };
  var inUse = pressureStart ?? timelineStart;
  // The cylinder in use before each switch of [addable], in its order.
  final inUseBefore = <String>[];

  // [missed] as a start deeper than its gas's MOD, or null when it is not.
  DeepStart? tooDeep(MissedSwitch missed, DiveTank tank) {
    final mod = maxOperatingDepthMeters(
      tank.gasMix.o2 / 100.0,
      maxPpO2: ppO2MaxBar,
      environment: environment,
    );
    return missed.depth > mod + QualityThresholds.modToleranceMeters
        ? (start: missed, modMeters: mod)
        : null;
  }

  // Offers a switch to [tank] at [t], unless it lies outside the profile,
  // shares the last switch's second (the switch editor allows one a
  // second) or lies deeper than the gas's MOD. [reported] says whether a
  // too-deep one is named.
  void offer(DiveTank tank, int at, {bool reported = true}) {
    if (!inProfile(at)) return;
    // A switch is made in the water. A cylinder that starts falling at the
    // surface after the first sample (a regulator tried between two descents
    // the entry joins) is switched to on the next descent (issue #5611).
    var t = at;
    if (t != firstSampleT &&
        qualityDepthAt(samples, t) < kSurfaceThresholdMeters) {
      final next = samples.firstWhereOrNull(
        (s) => s.t > at && s.depth >= kSurfaceThresholdMeters,
      );
      if (next == null) return;
      t = next.t;
      // Of several regulators tried at the surface, the diver descends on
      // the last one: it replaces an earlier try moved to the same sample,
      // and the cylinder in use goes back to the one before that try. Back
      // on that one, no switch is needed.
      if (addable.isNotEmpty && addable.last.t == t) {
        addable.removeLast();
        inUse = inUseBefore.removeLast();
        if (tank.id == inUse) return;
      }
    }
    if (addable.isNotEmpty && addable.last.t == t) return;
    final missed = startOf(tank, t);
    if (tooDeep(missed, tank) case final start?) {
      if (reported) deep.add(start);
      return;
    }
    addable.add(missed);
    inUseBefore.add(inUse);
    inUse = tank.id;
  }

  // On a two-cylinder dive, the diver left the cylinder in use at [left]
  // for the other one. A too-deep start of that one at the same moment is
  // already named; naming the inferred switch too would say it twice.
  void handOver(int left) {
    final other = openCircuit.firstWhere((c) => c.id != inUse);
    offer(
      other,
      left,
      reported: !deep.any(
        (d) =>
            d.start.tankId == other.id &&
            (d.start.t - left).abs() <= kGasSwitchClaimSeconds,
      ),
    );
  }

  // The pressures say the dive began on another cylinder than the timeline
  // starts on (issue #4335): the switch to it comes first.
  if (pressureStart != null && pressureStart != timelineStart) {
    offer(openCircuit.firstWhere((c) => c.id == pressureStart), firstSampleT);
  }

  for (final (i, turn) in turns.indexed) {
    if (turn.tank.id == inUse) {
      final left = turn.previousEnd;
      if (left == null || !wasLeft(inUse, left, turn.t)) continue;
      if (openCircuit.length != 2) {
        // Which cylinder is in use is unknown from here, but a later start
        // deeper than its gas's MOD is still one to name.
        return (
          addable: const <MissedSwitch>[],
          deep: [
            ...deep,
            for (final later in turns.skip(i + 1))
              ?tooDeep(startOf(later.tank, later.t), later.tank),
          ],
          unplaced: startOf(turn.tank, turn.t),
          startingTankId: pressureStart,
        );
      }
      handOver(left);
      if (turn.tank.id == inUse) continue;
    }
    offer(turn.tank, turn.t);
  }

  final heldFrom = turnsById[inUse]?.heldFrom;
  if (openCircuit.length == 2 &&
      heldFrom != null &&
      (addable.isEmpty || heldFrom > addable.last.t)) {
    final inWaterEnd = lastTimeBelowSurfaceThreshold(
      samples.map((s) => (t: s.t, depth: s.depth)),
    );
    if (inWaterEnd != null &&
        inWaterEnd - heldFrom >= kBreathHoldSeconds &&
        wasLeft(inUse, heldFrom, inWaterEnd)) {
      handOver(heldFrom);
    }
  }
  return (
    addable: addable,
    deep: deep,
    unplaced: null,
    startingTankId: pressureStart,
  );
}

/// Whether [mix] holds no more oxygen and no more helium than [than].
bool _noRicherThan(GasMix mix, GasMix than) =>
    mix.o2 <= than.o2 + 0.5 && mix.he <= than.he + 0.5;

/// [missed] as a JSON-safe map for a finding's params.
Map<String, Object?> missedSwitchParams(MissedSwitch missed, {double? mod}) => {
  'tankId': missed.tankId,
  'tankPosition': missed.tankPosition,
  't': missed.t,
  'depth': missed.depth,
  'o2Percent': missed.o2Percent,
  'hePercent': missed.hePercent,
  'modMeters': ?mod,
};
