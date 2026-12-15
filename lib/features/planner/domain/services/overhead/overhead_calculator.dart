import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// A diver as the overhead calculation sees them: gas in litres, so the
/// active diver's summed cylinders and a buddy's one cylinder read alike.
class OverheadDiver extends Equatable {
  /// Null for the active diver, who is the plan itself.
  final String? buddyId;
  final String name;
  final double volumeLiters;
  final double startLiters;
  final double floorLiters;
  final double sacLitersPerMinute;
  final double stressedSacLitersPerMinute;

  /// The active diver's back-gas cylinders by id, with their start pressure,
  /// for a turn pressure per cylinder. Empty for a buddy.
  final Map<String, ({double volume, double start})> cylinders;

  const OverheadDiver({
    required this.buddyId,
    required this.name,
    required this.volumeLiters,
    required this.startLiters,
    required this.floorLiters,
    required this.sacLitersPerMinute,
    required this.stressedSacLitersPerMinute,
    this.cylinders = const {},
  });

  bool get isActive => buddyId == null;
  double get usableLiters => math.max(0, startLiters - floorLiters);
  double get startBar => startLiters / volumeLiters;
  double get floorBar => floorLiters / volumeLiters;

  @override
  List<Object?> get props => [
    buddyId,
    name,
    volumeLiters,
    startLiters,
    floorLiters,
    sacLitersPerMinute,
    stressedSacLitersPerMinute,
    cylinders,
  ];
}

/// One diver's numbers on an overhead plan.
class OverheadDiverResult extends Equatable {
  final OverheadDiver diver;

  /// The share for the way in, litres: the rule's fraction of the usable gas.
  final double? shareLiters;

  /// The turn pressure by rule each diver reads on their gauge; for the
  /// active diver the summed back gas as one figure.
  final double? turnByRuleBar;

  /// The pressure expected when the team turns.
  final double pressureAtTurnBar;

  /// Gas above the floor at the point the check found worst for this diver
  /// as donor, and what the worst case needs there.
  final double haveLiters;
  final double needLiters;

  const OverheadDiverResult({
    required this.diver,
    required this.shareLiters,
    required this.turnByRuleBar,
    required this.pressureAtTurnBar,
    required this.haveLiters,
    required this.needLiters,
  });

  bool get covered => haveLiters >= needLiters;

  @override
  List<Object?> get props => [
    diver,
    shareLiters,
    turnByRuleBar,
    pressureAtTurnBar,
    haveLiters,
    needLiters,
  ];
}

/// The worst point the check found: a donor who cannot get themselves and
/// the neediest partner out from there.
class OverheadShortfall extends Equatable {
  final OverheadDiver donor;

  /// Null on a solo plan.
  final OverheadDiver? receiver;
  final int atSeconds;
  final double atDepth;
  final double haveLiters;
  final double needLiters;

  const OverheadShortfall({
    required this.donor,
    required this.receiver,
    required this.atSeconds,
    required this.atDepth,
    required this.haveLiters,
    required this.needLiters,
  });

  double get missingLiters => needLiters - haveLiters;

  @override
  List<Object?> get props => [
    donor,
    receiver,
    atSeconds,
    atDepth,
    haveLiters,
    needLiters,
  ];
}

/// Everything the overhead calculation found for a plan (issue #5534).
class OverheadOutcome extends Equatable {
  final OverheadRoute route;

  /// The rule's fraction, null when the plan has no turn rule.
  final double? fraction;

  /// The fraction used: the rule's, adjusted for current (D16).
  final double? adjustedFraction;

  /// Exit time with current over exit time without it; 1 without current.
  final double currentFactor;

  final int wayInSeconds;

  /// When the team turns: the first diver to use their share, else the end
  /// of the way in.
  final int turnSeconds;

  /// Whether a diver's share ends the way in early, rather than its end.
  final bool turnedByRule;

  final List<OverheadDiverResult> divers;

  /// The worst shortfall of the check, null when every point is covered.
  final OverheadShortfall? shortfall;

  final double stressFactor;
  final double problemSolvingMinutes;
  final double reserveBar;

  /// The team turn pressure per back-gas cylinder of the active diver, the
  /// figure the plan's gas row shows (D12): what they read when the team
  /// turns, their own rule pressure unless a buddy turns the team first.
  final Map<String, double> turnByCylinder;

  /// Where the exit's final climb ends, metres: the first stop the dive
  /// owes, or 0 when it follows its passage to the surface (D25). The
  /// profile draws the exit up to here, as the engine flew it.
  final double climbFloorMeters;

  const OverheadOutcome({
    required this.route,
    required this.fraction,
    required this.adjustedFraction,
    required this.currentFactor,
    required this.wayInSeconds,
    required this.turnSeconds,
    required this.turnedByRule,
    required this.divers,
    required this.shortfall,
    required this.stressFactor,
    required this.problemSolvingMinutes,
    required this.reserveBar,
    required this.turnByCylinder,
    this.climbFloorMeters = 0,
  });

  /// The plan goes on past the point the team turns by rule.
  bool get pastTurn => turnedByRule && turnSeconds < wayInSeconds;

  bool get blockedByCurrent => route.blockedByCurrent;

  @override
  List<Object?> get props => [
    route,
    fraction,
    adjustedFraction,
    currentFactor,
    wayInSeconds,
    turnSeconds,
    turnedByRule,
    divers,
    shortfall,
    stressFactor,
    problemSolvingMinutes,
    reserveBar,
    turnByCylinder,
    climbFloorMeters,
  ];
}

/// The size, litres, the plan engine breathes a cylinder with no size
/// set as. The team check uses it too, so it checks the gas the engine
/// charges.
const double planDefaultCylinderLiters = 11.0;

/// The team turn pressure and worst-case check of an overhead plan
/// (issue #5534). Ideal gas throughout: litres = volume x bar.
class OverheadCalculator {
  /// How often between segment boundaries the check looks, seconds.
  static const int checkStepSeconds = 30;

  const OverheadCalculator();

  /// The fraction of usable gas the plan's turn rule gives the way in;
  /// null when the plan has no rule.
  static double? ruleFraction(
    domain.TurnPressureRule? rule,
    double? customFraction,
  ) => switch (rule) {
    null || domain.TurnPressureRule.off => null,
    domain.TurnPressureRule.allUsable => 1.0,
    domain.TurnPressureRule.halves => 0.5,
    domain.TurnPressureRule.thirds => 1 / 3,
    domain.TurnPressureRule.custom => (customFraction ?? 1 / 3).clamp(0, 1),
  };

  /// The active diver from the plan: its back-gas cylinders summed, the
  /// plan's working RMV [sacLitersPerMinute] (resolved against the diver's
  /// settings), and the plan reserve on each cylinder. A cylinder with no
  /// size counts at [planDefaultCylinderLiters], as the engine breathes it.
  /// Null when no back-gas cylinder has a start pressure and a size above
  /// zero.
  static OverheadDiver? activeDiver({
    required domain.DivePlan plan,
    required String name,
    required double reserveBar,
    required double sacLitersPerMinute,
    required double stressFactor,
  }) {
    final cylinders = <String, ({double volume, double start})>{};
    for (final DiveTank tank in plan.tanks) {
      if (!backmountRoles.contains(tank.role)) continue;
      final volume = tank.volume ?? planDefaultCylinderLiters;
      final start = tank.startPressure;
      if (volume <= 0 || start == null || start <= 0) {
        continue;
      }
      cylinders[tank.id] = (volume: volume, start: start);
    }
    if (cylinders.isEmpty) return null;
    var volume = 0.0;
    var startLiters = 0.0;
    var floorLiters = 0.0;
    for (final c in cylinders.values) {
      volume += c.volume;
      startLiters += c.volume * c.start;
      floorLiters += c.volume * math.min(reserveBar, c.start);
    }
    final sac = sacLitersPerMinute;
    return OverheadDiver(
      buddyId: null,
      name: name,
      volumeLiters: volume,
      startLiters: startLiters,
      floorLiters: floorLiters,
      sacLitersPerMinute: sac,
      stressedSacLitersPerMinute: sac * stressFactor,
      cylinders: cylinders,
    );
  }

  static OverheadDiver buddyDiver(OverheadBuddy buddy, double stressFactor) =>
      OverheadDiver(
        buddyId: buddy.id,
        name: buddy.name,
        volumeLiters: buddy.cylinderLiters,
        startLiters: buddy.cylinderLiters * buddy.startBar,
        floorLiters: buddy.cylinderLiters * buddy.reserveBar,
        sacLitersPerMinute: buddy.sacLitersPerMinute,
        stressedSacLitersPerMinute: buddy.sacLitersPerMinute * stressFactor,
      );

  /// The stress factor: the stressed RMV over the working RMV, both as the
  /// engine resolves them for the plan, never below 1. A diver who sets
  /// both alike plans without stress.
  static double stressFactorOf({
    required double sacLitersPerMinute,
    required double stressedSacLitersPerMinute,
  }) {
    if (sacLitersPerMinute <= 0) return 1;
    return math.max(1, stressedSacLitersPerMinute / sacLitersPerMinute);
  }

  OverheadOutcome compute({
    required OverheadRoute route,
    required List<OverheadDiver> divers,
    required DiveEnvironment environment,
    required double? fraction,
    required double problemSolvingMinutes,
    required double stressFactor,
    required double reserveBar,
    double climbFloorMeters = 0,
  }) {
    // D16: current adjusts the fraction by f / k, never upwards.
    final withCurrent = route.exitSeconds();
    final withoutCurrent = route.exitSeconds(withCurrent: false);
    final k =
        (withCurrent != null && withoutCurrent != null && withoutCurrent > 0)
        ? withCurrent / withoutCurrent
        : 1.0;
    final adjusted = fraction == null
        ? null
        : (k > 1 ? fraction / k : fraction);

    final wayIn = route.wayIn;
    final end = route.wayInSeconds;

    double usedBy(OverheadDiver d, int seconds) {
      var liters = 0.0;
      for (final piece in wayIn) {
        if (piece.startSeconds >= seconds) break;
        final upTo = math.min(seconds, piece.endSeconds) - piece.startSeconds;
        final depth = _depthAt(piece, piece.startSeconds + upTo);
        final avg = (piece.leg.startDepth + depth) / 2;
        liters +=
            d.sacLitersPerMinute * environment.pressureAtDepth(avg) * upTo / 60;
      }
      return liters;
    }

    // Each diver's turn: when their use reaches their share.
    var turn = end;
    var turnedByRule = false;
    // The divers whose share is used up when the team turns.
    final turnedBy = <OverheadDiver>{};
    final shares = <OverheadDiver, double?>{};
    for (final d in divers) {
      final share = adjusted == null ? null : adjusted * d.usableLiters;
      shares[d] = share;
      if (share == null) continue;
      final at = _timeWhenUsed(d, share, wayIn, environment);
      // A share used up exactly at the end of the way in still turns the
      // team by the rule.
      if (at != null && at <= turn) {
        if (at < turn) turnedBy.clear();
        turn = at;
        turnedByRule = true;
        turnedBy.add(d);
      }
    }

    // The check, at every point of the way in up to the turn (D22). The
    // exit changes only where a piece ends: a passage swum end to end can
    // open a shorter way out. Both sides of that change are checked, the
    // last second before it with the longer exit as well as the moment it
    // opens. Within a piece of a passage swum for the first time the way
    // out is back the way the team came, so the gas held and the exit's
    // need move steadily, its ends bound the margin and the grid between
    // them follows the depth. On a passage already swum end to end both
    // ends lead out: the shortest way out runs back until some point along
    // it and onward after, so the exit is longest inside the piece. Such a
    // piece is checked every second.
    final limit = math.min(turn, end);
    final points = <int>{0, limit};
    // When each passage was first swum end to end, by its index.
    final completedAt = <int, int>{};
    for (final piece in wayIn) {
      if (piece.stepOffsetSeconds + piece.leg.durationSeconds >=
          piece.stepTotalSeconds) {
        completedAt.putIfAbsent(
          piece.step.passage.index,
          () => piece.endSeconds,
        );
      }
    }
    for (final piece in wayIn) {
      if (piece.startSeconds <= limit) points.add(piece.startSeconds);
      if (piece.endSeconds <= limit) {
        points.add(piece.endSeconds);
        if (piece.endSeconds > 0) points.add(piece.endSeconds - 1);
      }
      final completed = completedAt[piece.step.passage.index];
      if (completed != null && completed <= piece.startSeconds) {
        final last = math.min(piece.endSeconds, limit);
        for (var t = piece.startSeconds; t <= last; t++) {
          points.add(t);
        }
      }
    }
    for (var t = 0; t <= limit; t += checkStepSeconds) {
      points.add(t);
    }

    final worstByDonor = <OverheadDiver, ({double have, double need})>{};
    OverheadShortfall? worst;
    final sorted = points.toList()..sort();
    final exits = route.exitLegsAtEach(sorted);
    for (final t in sorted) {
      final exitLegs = exits[t];
      final legs = exitLegs == null
          ? null
          : _climbingTo(exitLegs, climbFloorMeters);
      final depth = _depthAtSeconds(wayIn, t);
      final exitNeeds = <OverheadDiver, double>{};
      for (final d in divers) {
        exitNeeds[d] = legs == null
            ? double.infinity
            : _exitLiters(d, legs, depth, environment, problemSolvingMinutes);
      }
      for (final donor in divers) {
        final have = donor.startLiters - usedBy(donor, t) - donor.floorLiters;
        OverheadDiver? receiver;
        var partner = 0.0;
        for (final other in divers) {
          if (identical(other, donor)) continue;
          if (exitNeeds[other]! > partner || receiver == null) {
            partner = exitNeeds[other]!;
            receiver = other;
          }
        }
        final need = exitNeeds[donor]! + partner;
        final previous = worstByDonor[donor];
        if (previous == null || need - have > previous.need - previous.have) {
          worstByDonor[donor] = (have: have, need: need);
        }
        // Where current cuts the team off there is no exit to need gas for:
        // the blocked-by-current issue says so, not an endless shortfall.
        if (need.isFinite &&
            need > have &&
            (worst == null || need - have > worst.missingLiters)) {
          worst = OverheadShortfall(
            donor: donor,
            receiver: receiver,
            atSeconds: t,
            atDepth: depth,
            haveLiters: have,
            needLiters: need,
          );
        }
      }
    }

    // The team turn pressure (D12): where a buddy's share turns the team
    // first, what the diver will read then, as the part of their own usable
    // gas used by the turn; otherwise their own rule pressure, which is
    // what turns the team, or the limit where the way in ends first.
    final turnByCylinder = <String, double>{};
    if (adjusted != null) {
      for (final d in divers.where((d) => d.isActive)) {
        final usedPart =
            turnedByRule && !turnedBy.contains(d) && d.usableLiters > 0
            ? math.min(adjusted, usedBy(d, turn) / d.usableLiters)
            : adjusted;
        for (final MapEntry(:key, :value) in d.cylinders.entries) {
          final floor = math.min(reserveBar, value.start);
          turnByCylinder[key] = value.start - usedPart * (value.start - floor);
        }
      }
    }

    return OverheadOutcome(
      route: route,
      fraction: fraction,
      adjustedFraction: adjusted,
      currentFactor: k,
      wayInSeconds: end,
      turnSeconds: turn,
      turnedByRule: turnedByRule,
      divers: [
        for (final d in divers)
          OverheadDiverResult(
            diver: d,
            shareLiters: shares[d],
            turnByRuleBar: shares[d] == null
                ? null
                : (d.startLiters - shares[d]!) / d.volumeLiters,
            pressureAtTurnBar:
                (d.startLiters - usedBy(d, turn)) / d.volumeLiters,
            haveLiters: worstByDonor[d]?.have ?? d.usableLiters,
            needLiters: worstByDonor[d]?.need ?? 0,
          ),
      ],
      shortfall: worst,
      stressFactor: stressFactor,
      problemSolvingMinutes: problemSolvingMinutes,
      reserveBar: reserveBar,
      turnByCylinder: turnByCylinder,
      climbFloorMeters: climbFloorMeters,
    );
  }

  /// [legs] with the final climb to the surface ending at [floorMeters],
  /// the first stop the engine finds the dive owes: the engine flies the
  /// ascent from there, and the ascent check charges it (D10, D25). The
  /// climb to that depth stays the exit's.
  static List<RouteLeg> _climbingTo(List<RouteLeg> legs, double floorMeters) {
    if (floorMeters <= 0 || legs.isEmpty || legs.last.endDepth > 0) {
      return legs;
    }
    var start = legs.length;
    while (start > 0 && legs[start - 1].endDepth < legs[start - 1].startDepth) {
      start--;
    }
    final result = legs.sublist(0, start);
    for (final leg in legs.sublist(start)) {
      if (leg.startDepth <= floorMeters) break;
      if (leg.endDepth >= floorMeters) {
        result.add(leg);
        continue;
      }
      final fraction =
          (leg.startDepth - floorMeters) / (leg.startDepth - leg.endDepth);
      result.add(
        RouteLeg(
          startDepth: leg.startDepth,
          endDepth: floorMeters,
          durationSeconds: (leg.durationSeconds * fraction).round(),
          tankId: leg.tankId,
          gasMix: leg.gasMix,
        ),
      );
      break;
    }
    return result;
  }

  static double _exitLiters(
    OverheadDiver d,
    List<RouteLeg> legs,
    double depth,
    DiveEnvironment environment,
    double problemSolvingMinutes,
  ) {
    final sac = d.stressedSacLitersPerMinute;
    var liters =
        sac * problemSolvingMinutes * environment.pressureAtDepth(depth);
    for (final leg in legs) {
      liters +=
          sac *
          environment.pressureAtDepth(leg.avgDepth) *
          leg.durationSeconds /
          60;
    }
    return liters;
  }

  static int? _timeWhenUsed(
    OverheadDiver d,
    double share,
    List<WayInPiece> wayIn,
    DiveEnvironment environment,
  ) {
    var used = 0.0;
    for (final piece in wayIn) {
      final leg = piece.leg;
      final liters =
          d.sacLitersPerMinute *
          environment.pressureAtDepth(leg.avgDepth) *
          leg.durationSeconds /
          60;
      if (used + liters >= share) {
        return piece.startSeconds +
            _secondsToUse(
              share - used,
              startRate:
                  d.sacLitersPerMinute *
                  environment.pressureAtDepth(leg.startDepth) /
                  60,
              endRate:
                  d.sacLitersPerMinute *
                  environment.pressureAtDepth(leg.endDepth) /
                  60,
              durationSeconds: leg.durationSeconds,
            );
      }
      used += liters;
    }
    return null;
  }

  /// Seconds into a leg at which [liters] have been used, the rate running
  /// linearly from [startRate] to [endRate] litres per second over
  /// [durationSeconds], as the depth does: the same integral [compute]'s use
  /// on the way in takes. An average rate would put the turn late on a leg
  /// that rises, where the deeper start burns gas faster.
  static int _secondsToUse(
    double liters, {
    required double startRate,
    required double endRate,
    required int durationSeconds,
  }) {
    if (liters <= 0 || durationSeconds <= 0) return 0;
    // used(t) = startRate * t + slope * t^2 / 2
    final slope = (endRate - startRate) / durationSeconds;
    final double t;
    if (slope.abs() < 1e-12) {
      if (startRate <= 0) return 0;
      t = liters / startRate;
    } else {
      final disc = startRate * startRate + 2 * slope * liters;
      t = (-startRate + math.sqrt(math.max(0, disc))) / slope;
    }
    return t.floor().clamp(0, durationSeconds);
  }

  static double _depthAt(WayInPiece piece, int seconds) {
    final leg = piece.leg;
    if (leg.durationSeconds == 0) return leg.endDepth;
    final f = ((seconds - piece.startSeconds) / leg.durationSeconds).clamp(
      0.0,
      1.0,
    );
    return leg.startDepth + (leg.endDepth - leg.startDepth) * f;
  }

  static double _depthAtSeconds(List<WayInPiece> wayIn, int seconds) {
    for (final piece in wayIn) {
      if (seconds <= piece.endSeconds) return _depthAt(piece, seconds);
    }
    return wayIn.isEmpty ? 0 : wayIn.last.leg.endDepth;
  }
}
