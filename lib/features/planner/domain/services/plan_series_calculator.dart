import 'package:submersion/core/deco/entities/esot_dose.dart';
import 'package:submersion/core/deco/entities/esot_gas.dart';
import 'package:submersion/core/deco/entities/esot_run.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/diving_day_run.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/entities/plan_series.dart';
import 'package:submersion/features/planner/domain/entities/series_follow.dart';
import 'package:submersion/features/planner/domain/services/esot_issue.dart';
import 'package:submersion/features/planner/domain/services/logged_dive_chain.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/plan_state_outcome.dart';

/// How long a dive's OTU is carried into a later dive's own figure.
const otuCarryWindow = Duration(hours: 24);

/// One dive of a series as computed: its inputs with everything the earlier
/// dives carry in applied, and the engine's outcome for them.
class SeriesDiveResult {
  final DivePlanState state;
  final PlanOutcome outcome;

  /// What the series itself raises about this dive (see [seriesIssuesFor]),
  /// also among [outcome]'s issues. Held apart for the live outcome, which the
  /// engine computes alone.
  final List<PlanIssue> seriesIssues;

  /// What the dive left behind if it has been dived; [outcome] stays the plan,
  /// for comparing against it.
  final SeriesFollow? actual;

  const SeriesDiveResult({
    required this.state,
    required this.outcome,
    this.seriesIssues = const [],
    this.actual,
  });

  /// How long the dive took: as dived, else as planned.
  int get runtimeSeconds {
    final logged = actual?.followed;
    return logged == null
        ? outcome.runtimeSeconds
        : logged.endInstant
              .difference(fromWallClockUtc(logged.start))
              .inSeconds;
  }

  /// The OTU of this dive alone: as dived, else as planned.
  double get ownOtu =>
      actual?.followed.otu ?? outcome.otuTotal - (state.initialOtu ?? 0);

  /// The ESOT (DMAC 35) of this dive alone: as dived, else as planned.
  double get ownEsot =>
      actual?.esotStatus?.esot ??
      outcome.esotTotal - (state.initialEsot?.dose ?? 0);
}

/// A surface interval shorter than this is flagged.
const shortSurfaceIntervalLimit = Duration(minutes: 10);

/// How much deeper than the dive before counts as a reverse profile.
const reverseProfileMarginMeters = 12.0;

/// What the series raises about the dive at [index], whose inputs with its
/// carry applied are [state], from [earlier]: the dives before it, in order.
/// A first dive that follows nothing has no dive before it, so raises nothing.
List<PlanIssue> seriesIssuesFor(
  List<PlanSeriesDive> dives,
  int index,
  DivePlanState state,
  double maxDepth,
  List<SeriesDiveResult> earlier, {
  required PlanEngineConfig config,
  SeriesFollow? follow,
}) {
  if (index == 0 && follow == null) return const [];
  // It has happened, so there is nothing left to warn about.
  if (dives[index].actual != null) return const [];
  final issues = <PlanIssue>[];

  final end = previousEnd(index, earlier, follow: follow);
  final start = state.startDateTime;
  final overlap = end == null || start == null || !dives[index].fixedStart
      ? Duration.zero
      : end.difference(fromWallClockUtc(start));
  final interval = state.surfaceInterval;
  if (overlap > Duration.zero) {
    issues.add(
      PlanIssue(
        type: PlanIssueType.startsBeforePreviousEnds,
        severity: PlanIssueSeverity.critical,
        message: 'Starts before the previous dive ends',
        // Fractional, so the message rounds a part minute up, not to zero.
        value: overlap.inSeconds / 60,
      ),
    );
  } else if (interval != null && interval < shortSurfaceIntervalLimit) {
    issues.add(
      PlanIssue(
        type: PlanIssueType.shortSurfaceInterval,
        severity: PlanIssueSeverity.warning,
        message: 'Surface interval under the limit',
        value: interval.inMinutes.toDouble(),
        threshold: shortSurfaceIntervalLimit.inMinutes.toDouble(),
      ),
    );
  }

  if (startsOwingDeco(state, config: config)) {
    issues.add(
      const PlanIssue(
        type: PlanIssueType.startsOwingDeco,
        severity: PlanIssueSeverity.critical,
        message: 'Starts with a deco obligation',
      ),
    );
  }

  final previousDepth = index == 0
      ? follow?.followed.maxDepth
      : earlier[index - 1].actual?.followed.maxDepth ??
            earlier[index - 1].outcome.maxDepth;
  if (previousDepth != null &&
      maxDepth > previousDepth + reverseProfileMarginMeters) {
    issues.add(
      PlanIssue(
        type: PlanIssueType.reverseProfile,
        severity: PlanIssueSeverity.warning,
        message: 'Deeper than the dive before',
        value: maxDepth,
        threshold: previousDepth,
      ),
    );
  }
  return issues;
}

/// Computes a repetitive series in order (issue #3565). Each dive after the
/// first starts from the dive before it: its tissues as they surfaced, after
/// the ascent and its stops, then off-gassed, and its CNS
/// decayed over the surface interval, the OTU of every dive that ended in
/// the last [otuCarryWindow], and each mapped tank at its source tank's end
/// pressure. The first dive starts from the logged dive it [follow]s, if
/// any, the same way; otherwise it is computed as given.
List<SeriesDiveResult> computeSeries(
  List<PlanSeriesDive> dives, {
  required PlanEngineConfig config,
  SeriesFollow? follow,
}) {
  final results = <SeriesDiveResult>[];
  for (var i = 0; i < dives.length; i++) {
    final state = carriedState(dives, i, results, follow: follow);
    final outcome = computeOutcomeForState(state, config: config);
    final issues = seriesIssuesFor(
      dives,
      i,
      state,
      outcome.maxDepth,
      results,
      config: config,
      follow: follow,
    );
    results.add(
      SeriesDiveResult(
        state: state,
        outcome: outcome.withIssues(issues),
        seriesIssues: issues,
        actual: dives[i].actual,
      ),
    );
  }
  return results;
}

/// The inputs of the dive at [index] with what the dives before it carry in
/// applied, from [earlier]: the results of the dives before it, in order.
/// The first dive carries from the logged dive it [follow]s, if any.
///
/// The dive's start and surface interval are settled here too: a dive with
/// a [PlanSeriesDive.fixedStart] takes its interval from the time since the
/// previous dive ended, and any other takes its start from that end plus its
/// interval. With no previous end to measure from (no start before it), the
/// interval leads and the dive has no start.
DivePlanState carriedState(
  List<PlanSeriesDive> dives,
  int index,
  List<SeriesDiveResult> earlier, {
  SeriesFollow? follow,
}) {
  final dive = dives[index];
  if (index == 0 && follow == null && dive.actual == null) return dive.state;

  final timing = _timing(dive, previousEnd(index, earlier, follow: follow));
  final timed = dive.state.copyWith(
    surfaceInterval: timing.interval,
    startDateTime: timing.start,
    clearStartDateTime: timing.start == null,
  );
  final carry = _carriedOtu(
    index,
    timing.interval,
    earlier,
    follow,
    day: timing.start == null ? null : _day(timing.start!),
  );
  final otu = carry.otu;
  final run = _otuRun(timing.start, otu, earlier, follow);
  final esot = _carriedEsot(index, timing, earlier, follow);

  if (index == 0 && follow == null) return timed;
  if (index == 0) {
    final tissues = follow!.endTissues;
    return timed.copyWith(
      initialTissueState: tissues,
      initialTissueEnvironment: follow.endEnvironment,
      clearInitialTissueState: tissues == null,
      initialCns: follow.endCns,
      initialOtu: otu,
      initialOtuRunDays: run?.days ?? 1,
      initialOtuRunPrior: run?.prior ?? 0,
      initialOtuEarlierDays: carry.earlierDays,
      initialEsot: esot.dose,
      initialEsotRun: esot.run,
      clearInitialEsotRun: esot.run == null,
      tanks: followedTankPressures(
        dive.state.tanks,
        follow,
        sources: dive.sourceTankIds,
        pinned: dive.pinnedTankIds,
      ),
    );
  }
  final previous = earlier[index - 1];

  final actual = previous.actual;
  final actualTissues = actual?.endTissues;
  final remaining = actual == null
      ? {
          for (final usage in previous.outcome.tankUsages)
            if (usage.remainingPressure case final pressure?)
              usage.tankId: pressure < 0 ? 0.0 : pressure,
        }
      : _remainingAsDived(previous.state.tanks, actual.endTanks);
  final before = {for (final tank in previous.state.tanks) tank.id: tank};
  final tanks = [
    for (final tank in dive.state.tanks)
      _carriedTank(
        tank,
        pinned: dive.pinnedTankIds.contains(tank.id),
        source: dive.sourceTankIds[tank.id],
        before: before,
        remaining: remaining,
      ),
  ];

  return timed.copyWith(
    // A dive that has been dived carries the tissues and CNS it really ended
    // with, in the conditions it was dived in; one with no profile to
    // analyse carries its plan's.
    initialTissueState:
        actualTissues ?? previous.outcome.surfacedTissue.compartments,
    initialTissueEnvironment: actualTissues != null
        ? actual!.endEnvironment
        : environmentForPlan(previous.state),
    initialCns: actual?.endCns ?? previous.outcome.cnsEnd,
    initialOtu: otu,
    initialOtuRunDays: run?.days ?? 1,
    initialOtuRunPrior: run?.prior ?? 0,
    initialOtuEarlierDays: carry.earlierDays,
    initialEsot: esot.dose,
    initialEsotRun: esot.run,
    clearInitialEsotRun: esot.run == null,
    tanks: tanks,
  );
}

/// The ESOT (DMAC 35) the dive at [index] starts with (#5254): the dose the
/// dive before it (or the followed dive) surfaced with, recovered over the
/// interval, and the run of diving days read for the dive's day. A dive
/// that has been dived carries what its log says. Without a start there is
/// no calendar, so no run: the dose alone carries.
({EsotDose dose, EsotRun? run}) _carriedEsot(
  int index,
  ({Duration interval, DateTime? start}) timing,
  List<SeriesDiveResult> earlier,
  SeriesFollow? follow,
) {
  EsotDose before;
  EsotRun? run;
  if (index == 0) {
    final status = follow?.esotStatus;
    before = status?.end ?? _loggedEsot(follow);
    run = status?.run;
  } else {
    final previous = earlier[index - 1];
    final logged = previous.actual?.esotStatus;
    if (logged != null) {
      before = logged.end;
      run = logged.run;
    } else {
      final state = previous.state;
      final rebreather = state.mode != PlanMode.oc;
      final airOnly = esotAirOnly(state.mode, state.tanks);
      before = (state.initialEsot ?? EsotDose.zero).plusDive(
        esot: previous.ownEsot,
        exposure: Duration(seconds: previous.runtimeSeconds),
        rebreather: rebreather,
      );
      final from = state.startDateTime;
      if (from != null) {
        final to = from.add(Duration(seconds: previous.runtimeSeconds));
        var dived = state.initialEsotRun ?? EsotRun.empty;
        for (
          var day = _day(from);
          !day.isAfter(lastDayOfDive(from, to));
          day = _nextDay(day)
        ) {
          dived = dived.withDive(
            day: day,
            counted: !airOnly,
            endDose: before.dose,
            rebreather: rebreather,
          );
        }
        run = dived;
      }
    }
  }
  final start = timing.start;
  return (
    dose: before.afterInterval(timing.interval),
    run: start == null || run == null ? null : run.asOf(_day(start)),
  );
}

/// The run of consecutive diving days the dive starting at [start] joins
/// (#5215): its days, and the OTU of its earlier dives beyond [carried], the
/// part the 24-hour carry already holds. Null without a [start]: with no
/// calendar there are no days to count.
({int days, double prior})? _otuRun(
  DateTime? start,
  double carried,
  List<SeriesDiveResult> earlier,
  SeriesFollow? follow,
) {
  if (start == null) return null;
  final dives = <({DateTime start, DateTime end, double otu})>[];
  final marked = <DateTime>{};
  void markDays(DateTime first, DateTime last) {
    for (var d = _day(first); !d.isAfter(last); d = _nextDay(d)) {
      marked.add(d);
    }
  }

  void mark(DateTime from, DateTime to) =>
      markDays(from, lastDayOfDive(from, to));

  final followedRun = follow?.otuRun;
  if (follow != null && followedRun != null) {
    // The logged run ends on the day the followed dive started, as
    // otuRunProvider counts it; one across midnight marks the next day too.
    // Day by day when known, so a later window can leave the oldest out.
    final followed = follow.followed;
    final last = _day(followed.start);
    final first = DateTime.utc(
      last.year,
      last.month,
      last.day - (followedRun.days - 1),
    );
    markDays(first, lastDayOfDive(followed.start, followed.end));
    final perDay = followedRun.perDay;
    if (perDay.length == followedRun.days) {
      for (final (i, otu) in perDay.indexed) {
        final day = DateTime.utc(first.year, first.month, first.day + i);
        dives.add((start: day, end: day, otu: otu));
      }
    } else {
      dives.add((start: last, end: last, otu: followedRun.otu));
    }
  } else if (follow != null) {
    for (final logged in follow.loggedDives) {
      mark(logged.start, logged.end);
      dives.add((start: logged.start, end: logged.end, otu: logged.otu ?? 0));
    }
  }
  for (final result in earlier) {
    final from = result.state.startDateTime;
    if (from == null) continue;
    final to = from.add(Duration(seconds: result.runtimeSeconds));
    mark(from, to);
    dives.add((start: from, end: to, otu: result.ownOtu));
  }

  var first = _day(start);
  var days = 1;
  while (days < OtuRun.maxDays) {
    final previous = DateTime.utc(first.year, first.month, first.day - 1);
    if (!marked.contains(previous)) break;
    first = previous;
    days++;
  }
  var total = 0.0;
  for (final dive in dives) {
    if (!lastDayOfDive(dive.start, dive.end).isBefore(first)) {
      total += dive.otu;
    }
  }
  final prior = total - carried;
  return (days: days, prior: prior < 0 ? 0.0 : prior);
}

/// The dose the followed dive surfaced with, from the logged dives of
/// [follow] alone, for when its own ESOT status could not be read. A dive
/// whose ESOT is not known makes the dose a minimum. No run is read from them.
EsotDose _loggedEsot(SeriesFollow? follow) {
  if (follow == null) return EsotDose.zero;
  final logged = follow.loggedDives;
  final status = esotStatusFor(
    dives: [
      for (final dive in logged)
        EsotDive(
          id: dive.id,
          entry: dive.start,
          exit: dive.end,
          esot: dive.esot ?? 0,
          // Not analysed: unknown. Analysed: what its analysis read, a
          // gauge dive staying unknown and a loop a rebreather.
          gas: dive.esot == null
              ? EsotGas.unknown
              : dive.esotGas ?? EsotGas.enriched,
        ),
    ],
    diveId: follow.followed.id,
    // The logged dives reach back to a 48-hour gap, so nothing before them
    // carries in.
    windowStart: logged.first.start.subtract(const Duration(days: 1)),
  );
  return status?.end ?? EsotDose.zero;
}

DateTime _day(DateTime t) => DateTime.utc(t.year, t.month, t.day);

DateTime _nextDay(DateTime d) => DateTime.utc(d.year, d.month, d.day + 1);

/// [tank] as a later dive starts it. It carries what was left in its source
/// tank only while that is the same tank, the same size and gas. A linked
/// tank that is no longer the same one starts full, at its rated pressure. A
/// pinned tank, or one with no link, keeps the pressure it was given.
DiveTank _carriedTank(
  DiveTank tank, {
  required bool pinned,
  required String? source,
  required Map<String, DiveTank> before,
  required Map<String, double> remaining,
}) {
  if (pinned || source == null) return tank;
  final from = before[source];
  if (from != null && sameCylinder(from, tank)) {
    final left = remaining[source];
    return left == null ? tank : tank.copyWith(startPressure: left);
  }
  return tank.copyWith(
    startPressure: tank.workingPressure ?? tank.startPressure,
  );
}

/// When the dive before the one at [index] ended, as a true instant (see
/// `diveEndInstant`): the followed dive's end for the first dive, else the
/// previous dive's start plus its runtime. Null when the dive before has no
/// start, or a first dive follows none.
DateTime? previousEnd(
  int index,
  List<SeriesDiveResult> earlier, {
  SeriesFollow? follow,
}) {
  if (index == 0) return follow?.followed.endInstant;
  final previous = earlier[index - 1];
  if (previous.actual case final actual?) return actual.followed.endInstant;
  final start = previous.state.startDateTime;
  if (start == null) return null;
  return fromWallClockUtc(
    start,
  ).add(Duration(seconds: previous.outcome.runtimeSeconds));
}

/// A dive's surface interval and start once settled against [previousEnd].
/// The start is clock digits stamped UTC, like the dive log's times; the
/// arithmetic runs on true instants so a daylight saving change in an
/// interval does not shift it by an hour.
({Duration interval, DateTime? start}) _timing(
  PlanSeriesDive dive,
  DateTime? previousEnd,
) {
  final own = dive.state.surfaceInterval ?? defaultSeriesSurfaceInterval;
  // A dive that has been dived started when it did.
  if (dive.actual?.followed case final logged?) {
    final since = previousEnd == null
        ? own
        : fromWallClockUtc(logged.start).difference(previousEnd);
    return (
      interval: since.isNegative ? Duration.zero : since,
      start: logged.start,
    );
  }
  if (previousEnd == null) return (interval: own, start: null);
  final start = dive.state.startDateTime;
  if (dive.fixedStart && start != null) {
    final since = fromWallClockUtc(start).difference(previousEnd);
    // A start before the dive before it ends computes from no interval at
    // all; the series checks report it.
    return (interval: since.isNegative ? Duration.zero : since, start: start);
  }
  return (interval: own, start: asWallClockUtc(previousEnd.add(own)));
}

/// The OTU of every earlier dive, logged ones the series [follow]s
/// included, that ended less than [otuCarryWindow] before the dive at
/// [index] starts, [interval] after the one before it. Times run from the
/// first planned dive's start; each dive starts its surface interval after
/// the one before ends, as settled in [earlier]. earlierDays is the part of
/// it from dives that ended on a calendar day before [day], the dive's own.
({double otu, double earlierDays}) _carriedOtu(
  int index,
  Duration interval,
  List<SeriesDiveResult> earlier,
  SeriesFollow? follow, {
  DateTime? day,
}) {
  bool beforeDay(DateTime? from, DateTime? to) =>
      day != null &&
      from != null &&
      to != null &&
      lastDayOfDive(from, to).isBefore(day);

  final ends = <int>[];
  var clock = 0;
  for (var j = 0; j < index; j++) {
    if (j > 0) clock += _intervalSeconds(earlier[j].state);
    clock += earlier[j].runtimeSeconds;
    ends.add(clock);
  }
  final start = index == 0 ? 0 : clock + interval.inSeconds;

  var otu = 0.0;
  var earlierDays = 0.0;
  if (follow != null) {
    // The first planned dive starts its interval when the followed dive ends.
    final followedEnd = follow.followed.end;
    final firstStart = index == 0
        ? interval.inSeconds
        : _intervalSeconds(earlier[0].state);
    for (final logged in follow.loggedDives) {
      final sinceEnd =
          start + firstStart + followedEnd.difference(logged.end).inSeconds;
      if (sinceEnd >= otuCarryWindow.inSeconds) continue;
      otu += logged.otu ?? 0;
      if (beforeDay(logged.start, logged.end)) earlierDays += logged.otu ?? 0;
    }
  }
  for (var j = 0; j < index; j++) {
    if (start - ends[j] >= otuCarryWindow.inSeconds) continue;
    otu += earlier[j].ownOtu;
    final from = earlier[j].state.startDateTime;
    final to = from?.add(Duration(seconds: earlier[j].runtimeSeconds));
    if (beforeDay(from, to)) earlierDays += earlier[j].ownOtu;
  }
  return (otu: otu, earlierDays: earlierDays);
}

/// What was left in each of [tanks] after the dive was dived, from the logged
/// [endTanks]: the tank in the same position when it holds the same gas, else
/// the first of that gas. A download can log different tanks from those planned.
Map<String, double> _remainingAsDived(
  List<DiveTank> tanks,
  List<DiveTank> endTanks,
) {
  bool sameGas(DiveTank a, DiveTank b) =>
      a.gasMix.roundedO2 == b.gasMix.roundedO2 &&
      a.gasMix.roundedHe == b.gasMix.roundedHe;
  final remaining = <String, double>{};
  for (final (index, tank) in tanks.indexed) {
    final logged = index < endTanks.length && sameGas(endTanks[index], tank)
        ? endTanks[index]
        : endTanks.where((t) => sameGas(t, tank)).firstOrNull;
    if (logged?.endPressure case final end?) {
      remaining[tank.id] = end < 0 ? 0.0 : end;
    }
  }
  return remaining;
}

int _intervalSeconds(DivePlanState state) =>
    (state.surfaceInterval ?? defaultSeriesSurfaceInterval).inSeconds;
