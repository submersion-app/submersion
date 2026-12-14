import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';

/// The gas limit a longer segment runs into first (#5426).
enum SegmentGasLimit {
  /// A cylinder, of the plan or the worst-case bailout, runs dry.
  gasOut,

  /// A back gas leaves the bottom under its rock-bottom minimum.
  minGas,

  /// An overhead plan's team cannot get out in the worst case from some
  /// point of the way in (issue #5534): the check that stands in for
  /// minimum gas there (D5). Not a cylinder's: its breach names none.
  overheadWorstCase,

  /// A back gas leaves the bottom under the plan's turn pressure.
  turnPressure,

  /// A cylinder of the plan ends the dive under the reserve.
  reserve,

  /// A bailout cylinder ends the worst-case bailout under the reserve.
  bailoutReserve,
}

/// Which limit, and on which cylinder.
class SegmentGasBreach extends Equatable {
  const SegmentGasBreach(this.limit, this.tankId);

  final SegmentGasLimit limit;
  final String tankId;

  @override
  List<Object?> get props => [limit, tankId];
}

enum MaxSegmentDurationStatus {
  /// [MaxSegmentDuration.maxMinutes] is the longest duration within every
  /// gas limit.
  found,

  /// No gas limit is reached up to the search cap.
  noLimit,

  /// The plan breaks a gas limit already at the segment's current duration.
  alreadyExceeded,

  /// No cylinder carries what the limits read (a start pressure, a size).
  unknown,

  /// The segment does not hold time at its depth, or is not in the plan.
  notApplicable,
}

/// Time-dependent limits that are not gas: shown beside the maximum, never
/// shortening it (#5426).
enum MaxDurationNote { cnsCritical, cnsHigh, otuHigh, esotHigh, decompression }

/// The answer for one segment.
class MaxSegmentDuration extends Equatable {
  const MaxSegmentDuration({
    required this.status,
    this.maxMinutes,
    this.limit,
    this.notes = const [],
  });

  final MaxSegmentDurationStatus status;

  /// The longest whole-minute duration ([MaxSegmentDurationStatus.found]),
  /// or the cap ([MaxSegmentDurationStatus.noLimit]).
  final int? maxMinutes;

  /// The limit one minute more would break, or the one already broken.
  final SegmentGasBreach? limit;

  /// Limits that are not gas (CNS, OTU, ESOT, a decompression obligation)
  /// which the plan reaches at [maxMinutes] but not at the current duration.
  /// Information only: they never shorten the result.
  final List<MaxDurationNote> notes;

  @override
  List<Object?> get props => [status, maxMinutes, limit, notes];
}

/// Issue types reported as notes beside the maximum.
const _noteFor = {
  PlanIssueType.cnsCritical: MaxDurationNote.cnsCritical,
  PlanIssueType.cnsWarning: MaxDurationNote.cnsHigh,
  PlanIssueType.otuHigh: MaxDurationNote.otuHigh,
  PlanIssueType.esotHigh: MaxDurationNote.esotHigh,
};

/// [plan] with the segment [segmentId] lasting [minutes]; every other
/// segment keeps its depth and duration.
domain.DivePlan withSegmentMinutes(
  domain.DivePlan plan,
  String segmentId,
  int minutes,
) => plan.copyWith(
  segments: [
    for (final segment in plan.segments)
      segment.id == segmentId
          ? segment.copyWith(durationSeconds: minutes * 60)
          : segment,
  ],
);

/// The first gas limit [outcome] (and on a loop plan its worst-case
/// [bailout]) breaks, or null when every cylinder keeps them all. Cylinders
/// the dive never breathes are skipped: an untouched cylinder filled below
/// the reserve is not the segment's limit.
SegmentGasBreach? firstGasBreach(
  PlanOutcome outcome,
  BailoutOutcome? bailout, {
  required double reservePressure,
}) {
  final found = <SegmentGasBreach>[];
  final overhead = outcome.overhead;
  for (final usage in outcome.tankUsages) {
    if (usage.litersUsed <= 0) continue;
    final remaining = usage.remainingPressure;
    final bottomEnd = usage.bottomEndPressure;
    if (remaining != null && remaining <= 0) {
      found.add(SegmentGasBreach(SegmentGasLimit.gasOut, usage.tankId));
    }
    if (bottomEnd != null) {
      final minGas = usage.minGasBar;
      if (minGas != null && bottomEnd < minGas) {
        found.add(SegmentGasBreach(SegmentGasLimit.minGas, usage.tankId));
      }
      // An overhead plan's bottom ends after its exit, far past the turn:
      // its turn is the team's, checked below (issue #5534).
      final turn = usage.turnPressureBar;
      if (overhead == null && turn != null && bottomEnd < turn) {
        found.add(SegmentGasBreach(SegmentGasLimit.turnPressure, usage.tankId));
      }
    }
    // The way in going on past the point the team turns by rule.
    if (overhead != null &&
        overhead.pastTurn &&
        overhead.turnByCylinder.containsKey(usage.tankId)) {
      found.add(SegmentGasBreach(SegmentGasLimit.turnPressure, usage.tankId));
    }
    if (remaining != null && remaining < reservePressure) {
      found.add(SegmentGasBreach(SegmentGasLimit.reserve, usage.tankId));
    }
  }
  // An overhead plan's back gas carries no minimum gas (D5): the team check
  // replaces it, and a worst case the team cannot get out of limits the
  // bottom as minimum gas does.
  if (overhead?.shortfall != null) {
    found.add(const SegmentGasBreach(SegmentGasLimit.overheadWorstCase, ''));
  }
  for (final usage in bailout?.bailoutTankUsages ?? const <PlanTankUsage>[]) {
    if (usage.litersUsed <= 0) continue;
    final remaining = usage.remainingPressure;
    if (remaining == null) continue;
    if (remaining <= 0) {
      found.add(SegmentGasBreach(SegmentGasLimit.gasOut, usage.tankId));
    } else if (remaining < reservePressure) {
      found.add(SegmentGasBreach(SegmentGasLimit.bailoutReserve, usage.tankId));
    }
  }
  if (found.isEmpty) return null;
  // The most severe first: running dry, then the bottom limits, then the
  // reserve, in the enum's order.
  found.sort((a, b) => a.limit.index.compareTo(b.limit.index));
  return found.first;
}

/// Whether any cylinder the limits read carries a pressure to compare.
bool _hasReadableCylinder(PlanOutcome outcome, BailoutOutcome? bailout) =>
    outcome.tankUsages.any(
      (u) => u.litersUsed > 0 && u.remainingPressure != null,
    ) ||
    (bailout?.bailoutTankUsages.any((u) => u.remainingPressure != null) ??
        false);

/// Finds the longest whole-minute duration a segment can take before a gas
/// limit is reached (#5426): reserve, minimum gas and turn pressure on the
/// plan's cylinders, on an overhead plan the team's worst case, and on a
/// loop plan the reserve of every bailout cylinder in the worst case. The
/// whole plan is recomputed for every probe, so the following segments' gas
/// and the extra decompression count.
///
/// The probes grow the duration exponentially until one breaks a limit, then
/// halve the gap: every limit only tightens with a longer segment, so the
/// search is sound and takes a dozen or so plan runs.
class MaxSegmentDurationSolver {
  const MaxSegmentDurationSolver({
    this.config = const PlanEngineConfig(),
    this.capMinutes = 600,
  });

  final PlanEngineConfig config;

  /// The longest duration searched, in minutes.
  final int capMinutes;

  MaxSegmentDuration solve(
    domain.DivePlan plan, {
    required String segmentId,
    TissueState? startState,
  }) {
    if (!_holdsTime(plan, segmentId)) {
      return const MaxSegmentDuration(
        status: MaxSegmentDurationStatus.notApplicable,
      );
    }
    final resolved = config.resolvedFor(plan);
    final engine = PlanEngine(config: resolved);
    final bailoutSolver = BailoutSolver(config: resolved);
    final withBailout = planMayHaveBailout(plan);

    ({PlanOutcome outcome, SegmentGasBreach? breach}) probe(int minutes) {
      final candidate = withSegmentMinutes(plan, segmentId, minutes);
      final outcome = engine.compute(candidate, startState: startState);
      final bailout = withBailout
          ? bailoutSolver.solve(candidate, startState: startState)
          : null;
      return (
        outcome: outcome,
        breach: firstGasBreach(
          outcome,
          bailout,
          reservePressure: resolved.reservePressure,
        ),
      );
    }

    final segment = plan.segments.firstWhere((s) => s.id == segmentId);
    final current = segment.durationSeconds ~/ 60;

    final base = engine.compute(plan, startState: startState);
    final baseBailout = withBailout
        ? bailoutSolver.solve(plan, startState: startState)
        : null;
    if (!_hasReadableCylinder(base, baseBailout)) {
      return const MaxSegmentDuration(status: MaxSegmentDurationStatus.unknown);
    }
    final baseBreach = firstGasBreach(
      base,
      baseBailout,
      reservePressure: resolved.reservePressure,
    );
    if (baseBreach != null) {
      return _shorterMaximum(
        current: current,
        breach: baseBreach,
        base: base,
        probe: probe,
      );
    }

    // A segment already longer than the cap searches up to its own length,
    // so the answer never reads below what the field holds.
    final cap = math.max(capMinutes, current);
    // [low] passes, [high] breaks (or is past the cap).
    var low = current;
    var lowOutcome = base;
    int? high;
    SegmentGasBreach? highBreach;
    var step = 1;
    while (low < cap) {
      final next = (low + step).clamp(0, cap);
      final result = probe(next);
      if (result.breach != null) {
        high = next;
        highBreach = result.breach;
        break;
      }
      low = next;
      lowOutcome = result.outcome;
      step *= 2;
    }
    if (high == null) {
      return MaxSegmentDuration(
        status: MaxSegmentDurationStatus.noLimit,
        maxMinutes: cap,
        notes: _notes(base, lowOutcome),
      );
    }
    while (high! - low > 1) {
      final mid = (low + high) ~/ 2;
      final result = probe(mid);
      if (result.breach != null) {
        high = mid;
        highBreach = result.breach;
      } else {
        low = mid;
        lowOutcome = result.outcome;
      }
    }
    return MaxSegmentDuration(
      status: MaxSegmentDurationStatus.found,
      maxMinutes: low,
      limit: highBreach,
      notes: _notes(base, lowOutcome),
    );
  }

  /// The maximum for a segment whose [current] duration already breaks a
  /// limit: searched downward from [current], so the editor offers the
  /// longest duration that fits rather than only the breach. Only when even
  /// one minute breaks a limit, which then lies elsewhere in the plan, does
  /// the answer stay [MaxSegmentDurationStatus.alreadyExceeded].
  MaxSegmentDuration _shorterMaximum({
    required int current,
    required SegmentGasBreach breach,
    required PlanOutcome base,
    required ({PlanOutcome outcome, SegmentGasBreach? breach}) Function(int)
    probe,
  }) {
    const floor = 1;
    final atFloor = current > floor ? probe(floor) : null;
    if (atFloor == null || atFloor.breach != null) {
      return MaxSegmentDuration(
        status: MaxSegmentDurationStatus.alreadyExceeded,
        limit: atFloor?.breach ?? breach,
      );
    }
    // [low] passes, [high] breaks.
    var low = floor;
    var lowOutcome = atFloor.outcome;
    var high = current;
    var highBreach = breach;
    while (high - low > 1) {
      final mid = (low + high) ~/ 2;
      final result = probe(mid);
      if (result.breach != null) {
        high = mid;
        highBreach = result.breach!;
      } else {
        low = mid;
        lowOutcome = result.outcome;
      }
    }
    return MaxSegmentDuration(
      status: MaxSegmentDurationStatus.found,
      maxMinutes: low,
      limit: highBreach,
      notes: _notes(base, lowOutcome),
    );
  }

  /// Whether [segmentId] holds time at its depth: a flat leg, or one split
  /// into travel at the configured rate and a hold. A leg stretched across a
  /// depth change would only change its rate.
  static bool _holdsTime(domain.DivePlan plan, String segmentId) {
    final ordered = [...plan.segments]
      ..sort((a, b) => a.order.compareTo(b.order));
    const chain = SegmentChain();
    for (final leg in chain.resolve(ordered)) {
      if (leg.segment.id != segmentId) continue;
      return leg.phase.isFlat || leg.segment.splitAtConfiguredRate;
    }
    return false;
  }

  static List<MaxDurationNote> _notes(PlanOutcome base, PlanOutcome atMax) {
    final before = base.issues.map((i) => i.type).toSet();
    final notes = {
      for (final issue in atMax.issues)
        if (!before.contains(issue.type)) ?_noteFor[issue.type],
      if (!base.owesDecompression && atMax.owesDecompression)
        MaxDurationNote.decompression,
    };
    // CNS over its limit says more than CNS high; one line is enough.
    final cnsCritical = notes.contains(MaxDurationNote.cnsCritical);
    return [
      for (final note in MaxDurationNote.values)
        if (notes.contains(note) &&
            !(cnsCritical && note == MaxDurationNote.cnsHigh))
          note,
    ];
  }
}
