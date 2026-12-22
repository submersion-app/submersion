import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_times.dart';
import 'package:submersion/features/dive_log/domain/services/diving_day_run.dart';
import 'package:submersion/features/dive_log/domain/services/otu_window_split.dart';

/// Resolves a dive's profile analysis; null when it has no profile.
typedef ProfileAnalysisLookup =
    Future<ProfileAnalysis?> Function(String diveId);

/// How far before a window's start a dive can begin and still reach into it.
///
/// Callers widen their dive query by this much so a dive that started the
/// evening before a window opens (and crossed midnight into it) is found.
const otuWindowLookback = Duration(days: 1);

/// [dives] without the plans that are not part of [current]'s history.
///
/// A plan nobody has dived left nothing behind, so a dive that happened counts
/// none. Such a plan models a day of diving that has not happened yet, so it
/// counts the plans back to the last real dive before it, which is as far as
/// the residual lookback reads them (issue #3924).
Iterable<DiveTimes> withoutUndivedPlans(
  DiveTimes current,
  Iterable<DiveTimes> dives,
) {
  if (!current.isUndivedPlan) return dives.where((d) => !d.isUndivedPlan);

  final logged = dives
      .where(
        (d) =>
            !d.isUndivedPlan &&
            d.effectiveEntryTime.isBefore(current.effectiveEntryTime),
      )
      .map((d) => d.effectiveEntryTime);
  if (logged.isEmpty) return dives;
  final lastLogged = logged.reduce((a, b) => a.isAfter(b) ? a : b);
  return dives.where(
    (d) => !d.isUndivedPlan || !d.effectiveEntryTime.isBefore(lastLogged),
  );
}

/// Earliest dive start a query must reach to find every dive in an OTU run
/// ending on [lastDay]'s calendar day.
DateTime otuRunQueryStart(DateTime lastDay) => DateTime.utc(
  lastDay.year,
  lastDay.month,
  lastDay.day - (OtuRun.maxDays - 1),
).subtract(otuWindowLookback);

/// OTU over the run of consecutive diving days ending on [lastDay], counting
/// what [dives] accrued from the run's first day up to [to].
///
/// [dives] must reach back to [otuRunQueryStart]; see [divingDayRun].
Future<OtuRun> sumOtuRun({
  required Iterable<DiveTimes> dives,
  required DateTime lastDay,
  required DateTime to,
  required ProfileAnalysisLookup analysisOf,
}) async {
  final list = dives.toList();
  final run = divingDayRun(dives: list, lastDay: lastDay);
  // One window per day, the last running on to [to]. They read the same
  // analyses, so all but the first reuse its lookups.
  final perDay = await Future.wait([
    for (var i = 0; i < run.days; i++)
      sumOtuInWindow(
        dives: list,
        from: _dayAfter(run.start, i),
        to: i == run.days - 1 ? to : _dayAfter(run.start, i + 1),
        analysisOf: analysisOf,
      ),
  ]);
  return OtuRun(
    otu: perDay.fold(0.0, (sum, day) => sum + day),
    days: run.days,
    dayOtu: perDay.last,
    startedEarlier: run.startedEarlier,
    perDay: perDay,
  );
}

DateTime _dayAfter(DateTime day, int days) =>
    DateTime.utc(day.year, day.month, day.day + days);

/// Total OTU that [dives] accrued inside `[from, to)`.
///
/// The one place OTU totals are summed: the run total for a dive
/// (`otuRunProvider`) or for now (`cnsOtuSnapshotProvider`) and the residual
/// same-day OTU carried into a dive (`_computeResidualOtu`) differ only in
/// which dives they pass and where the window sits.
///
/// A dive crossing a window edge contributes only the part it accrued inside
/// the window (see [OtuWindowSplit]). A dive without an analysis contributes
/// nothing. Analyses are independent, so they are resolved together.
Future<double> sumOtuInWindow({
  required Iterable<DiveTimes> dives,
  required DateTime from,
  required DateTime to,
  required ProfileAnalysisLookup analysisOf,
}) async {
  final overlapping = dives.where((d) => _overlaps(d, from, to)).toList();
  final analyses = await Future.wait([
    for (final dive in overlapping) analysisOf(dive.id),
  ]);

  var total = 0.0;
  for (var i = 0; i < overlapping.length; i++) {
    final analysis = analyses[i];
    if (analysis == null) continue;
    final dive = overlapping[i];
    total += OtuWindowSplit.otuWithin(
      totalOtu: analysis.o2Exposure.otu,
      otuCurve: analysis.otuCurve,
      curveTimestamps: _curveTimestamps(analysis),
      diveStart: dive.effectiveEntryTime,
      diveEnd: dive.effectiveExitTime,
      from: from,
      to: to,
    );
  }
  return total;
}

bool _overlaps(DiveTimes dive, DateTime from, DateTime to) {
  final start = dive.effectiveEntryTime;
  if (!start.isBefore(to)) return false;
  return dive.effectiveExitTime.isAfter(from) || !start.isBefore(from);
}

/// Seconds-from-start of each [ProfileAnalysis.otuCurve] sample.
///
/// The analysis keeps no timestamp list of its own; its ascent-rate series is
/// computed from the same samples as the OTU curve, one point per sample, so
/// it carries them. Null when the two do not line up, which makes the split
/// fall back to elapsed time.
List<int>? _curveTimestamps(ProfileAnalysis analysis) {
  final curve = analysis.otuCurve;
  final rates = analysis.ascentRates;
  if (curve == null || rates.length != curve.length) return null;
  return [for (final point in rates) point.timestamp];
}
