import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/features/planner/domain/entities/plan_series.dart';
import 'package:submersion/features/planner/domain/entities/series_follow.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/plan_series_calculator.dart';
import 'package:submersion/features/planner/domain/services/plan_series_edits.dart';

import 'series_fixtures.dart';

/// A planned dive joins the run of consecutive diving days it falls in
/// (#5215): the days before it that had a dive, logged or planned, and their
/// OTU beyond what the 24-hour carry already holds.

const _config = PlanEngineConfig();

void main() {
  final followedEnd = DateTime.utc(2026, 10, 25, 11);

  // Three diving days up to the followed dive: 400 OTU, 40 of it the
  // followed dive's own, on its day.
  SeriesFollow follow() => SeriesFollow(
    loggedDives: [seriesLoggedDive('followed', followedEnd, otu: 40)],
    otuRun: const OtuRun(otu: 400, days: 3, dayOtu: 40),
  );

  PlanSeries followedAfter(Duration interval) => followDive(
    PlanSeries.single(seriesDiveState()),
    follow(),
    surfaceInterval: interval,
    newId: idSequence('t'),
  );

  ({int? days, double? prior, double? carried, double? earlierDays}) runOf(
    PlanSeries series,
  ) {
    final state = computeSeries(
      series.dives,
      config: _config,
      follow: series.follow,
    ).first.state;
    return (
      days: state.initialOtuRunDays,
      prior: state.initialOtuRunPrior,
      carried: state.initialOtu,
      earlierDays: state.initialOtuEarlierDays,
    );
  }

  test('a dive the same day continues the followed dive\'s run', () {
    final run = runOf(followedAfter(const Duration(hours: 1)));
    expect(run.days, 3);
    // The followed dive is in the 24-hour carry; the rest of the run is not.
    expect(run.carried, 40);
    expect(run.prior, 360);
  });

  test('a dive the next day adds a day to the run', () {
    final run = runOf(followedAfter(const Duration(hours: 20)));
    expect(run.days, 4);
    expect(run.carried, 40);
    expect(run.prior, 360);
    // The carried 40 is from the day before, not this dive's day.
    expect(run.earlierDays, 40);
  });

  test('a dive the same day carries its day\'s OTU as today\'s', () {
    expect(runOf(followedAfter(const Duration(hours: 1))).earlierDays, 0);
  });

  test('a followed dive surfacing exactly at midnight ends on the day '
      'before', () {
    // 23:15 on the 25th to 00:00 on the 26th, then a dive 40 hours later on
    // the 27th: the 26th had no dive, so a new run starts.
    final atMidnight = SeriesFollow(
      loggedDives: [
        seriesLoggedDive('followed', DateTime.utc(2026, 10, 26), otu: 40),
      ],
      otuRun: const OtuRun.singleDay(40),
    );
    final series = followDive(
      PlanSeries.single(seriesDiveState()),
      atMidnight,
      surfaceInterval: const Duration(hours: 40),
      newId: idSequence('m'),
    );
    expect(runOf(series).days, 1);
  });

  test('a dive after 15 days in a row leaves the oldest day out (#5215 '
      'review)', () {
    // Fifteen days of 100 OTU up to the followed dive's day; the planned dive
    // the next day counts the 14 of them still inside its 15 days.
    final longRun = SeriesFollow(
      loggedDives: [seriesLoggedDive('followed', followedEnd, otu: 100)],
      otuRun: OtuRun(
        otu: 1500,
        days: 15,
        dayOtu: 100,
        perDay: List.filled(15, 100.0),
      ),
    );
    final series = followDive(
      PlanSeries.single(seriesDiveState()),
      longRun,
      surfaceInterval: const Duration(hours: 20),
      newId: idSequence('l'),
    );
    final run = runOf(series);
    expect(run.days, 15);
    expect(run.carried, 100);
    // 1400 in the window, less the followed dive's 100 already carried.
    expect(run.prior, 1300);
  });

  test('a whole day without a dive starts a new run', () {
    // Ends 11:00 on the 25th; 40 hours on is 03:00 on the 27th.
    final run = runOf(followedAfter(const Duration(hours: 40)));
    expect(run.days, 1);
    expect(run.prior, 0);
    expect(run.carried, 0);
  });

  test('planned dives on earlier days count toward the run', () {
    // Dive A at 09:00 on the 27th; B 25 hours after A ends, on the 28th:
    // out of the 24-hour carry but in the run.
    var series = PlanSeries.single(
      seriesDiveState().copyWith(startDateTime: DateTime.utc(2026, 10, 27, 9)),
    );
    series = appendDive(series, newId: idSequence());
    series = updateDiveState(
      series,
      1,
      series.dives[1].state.copyWith(
        surfaceInterval: const Duration(hours: 25),
      ),
    );
    final results = computeSeries(series.dives, config: _config);
    final ownA = results[0].outcome.otuTotal;

    expect(results[1].state.initialOtu, 0);
    expect(results[1].state.initialOtuRunDays, 2);
    expect(results[1].state.initialOtuRunPrior, closeTo(ownA, 1e-9));
  });

  test('a series without a date has no calendar to count days on', () {
    var series = PlanSeries.single(seriesDiveState());
    series = appendDive(series, newId: idSequence());
    final second = computeSeries(series.dives, config: _config)[1].state;

    expect(second.initialOtuRunDays, 1);
    expect(second.initialOtuRunPrior, 0);
    expect(second.initialOtuEarlierDays, 0);
  });

  test('clearing a dive\'s start drops the run it was carried with', () {
    var series = PlanSeries.single(
      seriesDiveState().copyWith(startDateTime: DateTime.utc(2026, 10, 27, 9)),
    );
    series = appendDive(series, newId: idSequence());
    series = updateDiveState(
      series,
      1,
      series.dives[1].state.copyWith(
        surfaceInterval: const Duration(hours: 25),
      ),
    );
    final dated = computeSeries(series.dives, config: _config);
    expect(dated[1].state.initialOtuRunDays, 2);

    // The carried state is what the series keeps; without a start on the
    // first dive there is no calendar any more.
    series = updateDiveState(series, 1, dated[1].state);
    series = setDiveStart(series, 0, null);
    final undated = computeSeries(series.dives, config: _config);
    expect(undated[1].state.initialOtuRunDays, 1);
    expect(undated[1].state.initialOtuRunPrior, 0);
  });
}
