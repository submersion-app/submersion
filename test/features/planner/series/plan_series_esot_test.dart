import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/esot_dose.dart';
import 'package:submersion/core/deco/entities/esot_gas.dart';
import 'package:submersion/core/deco/entities/esot_run.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/planner/domain/entities/plan_series.dart';
import 'package:submersion/features/planner/domain/entities/series_follow.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/plan_series_calculator.dart';
import 'package:submersion/features/planner/domain/services/plan_series_edits.dart';

import 'series_fixtures.dart';

/// ESOT (DMAC 35) carries from dive to dive in a series and from the logged
/// dive it follows (#5254): the dose recovers over each interval and resets
/// after 12 h, and the run counts every non-air day.

const _config = PlanEngineConfig();
const _air = GasMix(o2: 21);

DivePlanState _air15(String id) {
  final state = seriesDiveState(id: id, depth: 15);
  return state.copyWith(
    tanks: [state.tanks.first.copyWith(gasMix: _air)],
    segments: [
      for (final segment in state.segments) segment.copyWith(gasMix: _air),
    ],
  );
}

PlanSeries _twoDives(Duration interval, {DateTime? start}) {
  var series = PlanSeries.single(
    start == null
        ? seriesDiveState()
        : seriesDiveState().copyWith(startDateTime: start),
  );
  series = appendDive(series, newId: idSequence());
  return updateDiveState(
    series,
    1,
    series.dives[1].state.copyWith(surfaceInterval: interval),
  );
}

EsotDose _endOf(SeriesDiveResult result) =>
    (result.state.initialEsot ?? EsotDose.zero).plusDive(
      esot: result.ownEsot,
      exposure: Duration(seconds: result.runtimeSeconds),
    );

void main() {
  final day27 = DateTime.utc(2026, 10, 27, 9);

  test('a dive 3 hours on starts with the first dive\'s dose recovered', () {
    final results = computeSeries(
      _twoDives(const Duration(hours: 3), start: day27).dives,
      config: _config,
    );
    expect(results[0].ownEsot, greaterThan(0));
    final expected = _endOf(results[0]).afterInterval(const Duration(hours: 3));
    final carried = results[1].state.initialEsot!;
    expect(carried.dose, closeTo(expected.dose, 1e-9));
    expect(carried.dose, greaterThan(0));
    expect(carried.exposureHours, closeTo(expected.exposureHours, 1e-9));
    expect(
      results[1].outcome.esotTotal,
      closeTo(carried.dose + results[1].ownEsot, 1e-6),
    );
  });

  test('13 hours on the dose has reset', () {
    final results = computeSeries(
      _twoDives(const Duration(hours: 13), start: day27).dives,
      config: _config,
    );
    expect(results[1].state.initialEsot, EsotDose.zero);
  });

  test('without a date the dose still carries but no run is counted', () {
    final results = computeSeries(
      _twoDives(const Duration(hours: 2)).dives,
      config: _config,
    );
    expect(results[1].state.initialEsot!.dose, greaterThan(0));
    expect(results[1].state.initialEsotRun, isNull);
  });

  test('a dive the next day joins the run on its next day', () {
    final results = computeSeries(
      _twoDives(const Duration(hours: 22), start: day27).dives,
      config: _config,
    );
    final run = results[1].state.initialEsotRun!;
    expect(run.days, 1);
    expect(run.dayNumber, 2);
    expect(run.dayCap, 500);
  });

  test('a follow four days into a run puts the next day\'s plan on day 5', () {
    final followedEnd = DateTime.utc(2026, 10, 25, 11);
    final follow = SeriesFollow(
      loggedDives: [seriesLoggedDive('followed', followedEnd)],
      esotStatus: EsotStatus(
        esot: 150,
        start: EsotDose.zero,
        end: const EsotDose(dose: 150, exposureHours: 1),
        run: EsotRun(
          countedDays: [
            for (var d = 22; d <= 25; d++) DateTime.utc(2026, 10, d),
          ],
          highestDose: 300,
        ),
      ),
    );
    final series = followDive(
      PlanSeries.single(seriesDiveState()),
      follow,
      surfaceInterval: const Duration(hours: 20),
      newId: idSequence('f'),
    );
    final first = computeSeries(
      series.dives,
      config: _config,
      follow: series.follow,
    ).first;
    final run = first.state.initialEsotRun!;
    expect(run.days, 4);
    expect(run.dayNumber, 5);
    expect(run.dayCap, 500);
    // 20 hours on, the followed dive's dose has reset.
    expect(first.state.initialEsot, EsotDose.zero);
  });

  test('an air dive on the next day adds no day to the run', () {
    var series = PlanSeries.single(
      seriesDiveState().copyWith(startDateTime: day27),
    );
    series = appendDive(series, newId: idSequence());
    series = updateDiveState(
      series,
      1,
      _air15(
        series.dives[1].state.id,
      ).copyWith(surfaceInterval: const Duration(hours: 22)),
    );
    series = appendDive(series, newId: idSequence('c'));
    series = updateDiveState(
      series,
      2,
      series.dives[2].state.copyWith(
        surfaceInterval: const Duration(hours: 22),
      ),
    );
    final results = computeSeries(series.dives, config: _config);
    final third = results[2].state.initialEsotRun!;
    // Day 1 counted, day 2 air only (a rest day), day 3 is the run's second.
    expect(third.days, 1);
    expect(third.dayNumber, 2);
  });

  test('an air dive 3 hours on adds to the dose but not the run', () {
    var series = PlanSeries.single(
      seriesDiveState().copyWith(startDateTime: day27),
    );
    series = appendDive(series, newId: idSequence());
    series = updateDiveState(
      series,
      1,
      _air15(
        series.dives[1].state.id,
      ).copyWith(surfaceInterval: const Duration(hours: 3)),
    );
    series = appendDive(series, newId: idSequence('c'));
    series = updateDiveState(
      series,
      2,
      series.dives[2].state.copyWith(surfaceInterval: const Duration(hours: 3)),
    );
    final results = computeSeries(series.dives, config: _config);
    final third = results[2].state;
    expect(results[1].ownEsot, greaterThan(0));
    expect(
      third.initialEsot!.dose,
      closeTo(
        _endOf(results[1]).afterInterval(const Duration(hours: 3)).dose,
        1e-9,
      ),
    );
    expect(third.initialEsotRun!.days, 1);
  });

  test('a follow whose ESOT could not be read carries its logged dives', () {
    final followedEnd = DateTime.utc(2026, 10, 25, 11);
    final follow = SeriesFollow(
      loggedDives: [
        seriesLoggedDive(
          'earlier',
          followedEnd.subtract(const Duration(hours: 3)),
        ).copyWith(esot: 150),
        seriesLoggedDive('followed', followedEnd).copyWith(esot: 200),
      ],
    );
    final series = followDive(
      PlanSeries.single(seriesDiveState()),
      follow,
      surfaceInterval: const Duration(hours: 2),
      newId: idSequence('f'),
    );
    final first = computeSeries(
      series.dives,
      config: _config,
      follow: series.follow,
    ).first;
    final expected = EsotDose.zero
        .plusDive(esot: 150, exposure: const Duration(minutes: 45))
        .afterInterval(const Duration(hours: 2, minutes: 15))
        .plusDive(esot: 200, exposure: const Duration(minutes: 45))
        .afterInterval(const Duration(hours: 2));
    expect(first.state.initialEsot!.dose, closeTo(expected.dose, 1e-9));
    expect(first.state.initialEsotRun, isNull);
  });

  test('the logged fallback keeps a gauge dive\'s minimum and a loop\'s '
      'rebreather flag', () {
    final followedEnd = DateTime.utc(2026, 10, 25, 11);
    final follow = SeriesFollow(
      loggedDives: [
        seriesLoggedDive(
          'gauge',
          followedEnd.subtract(const Duration(hours: 3)),
        ).copyWith(esot: 0, esotGas: EsotGas.unknown),
        seriesLoggedDive(
          'ccr',
          followedEnd,
        ).copyWith(esot: 200, esotGas: EsotGas.rebreather),
      ],
    );
    final series = followDive(
      PlanSeries.single(seriesDiveState()),
      follow,
      surfaceInterval: const Duration(hours: 2),
      newId: idSequence('g'),
    );
    final carried = computeSeries(
      series.dives,
      config: _config,
      follow: series.follow,
    ).first.state.initialEsot!;
    expect(carried.isMinimum, isTrue);
    expect(carried.includesRebreather, isTrue);
  });

  test('a dived dive carries its logged ESOT, not its plan\'s', () {
    final series = _twoDives(const Duration(hours: 1), start: day27);
    final firstId = series.dives[0].state.id;
    final loggedEnd = DateTime.utc(2026, 10, 27, 10);
    final logged = SeriesFollow(
      loggedDives: [seriesLoggedDive('logged', loggedEnd)],
      esotStatus: EsotStatus(
        esot: 400,
        start: EsotDose.zero,
        end: const EsotDose(dose: 400, exposureHours: 1),
        run: EsotRun(
          countedDays: [DateTime.utc(2026, 10, 27)],
          highestDose: 400,
        ),
      ),
    );
    final results = computeSeries(
      series.withActuals({firstId: logged}).dives,
      config: _config,
    );
    expect(results[0].ownEsot, 400);
    expect(
      results[1].state.initialEsot!.dose,
      closeTo(
        const EsotDose(
          dose: 400,
          exposureHours: 1,
        ).afterInterval(const Duration(hours: 1)).dose,
        1e-9,
      ),
    );
    expect(results[1].state.initialEsotRun!.highestDose, 400);
  });

  test('clearing the first dive\'s start drops the carried run', () {
    var series = _twoDives(const Duration(hours: 22), start: day27);
    final dated = computeSeries(series.dives, config: _config);
    expect(dated[1].state.initialEsotRun, isNotNull);

    series = updateDiveState(series, 1, dated[1].state);
    series = setDiveStart(series, 0, null);
    final undated = computeSeries(series.dives, config: _config);
    expect(undated[1].state.initialEsotRun, isNull);
  });
}
