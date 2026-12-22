import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

/// The planner's OTU warning follows REPEX (#5215): the run's total against
/// the table for its length, and the dive's day against 850.

const _ean32 = GasMix(o2: 32);
const _engine = PlanEngine();

domain.DivePlan _plan({
  double startOtu = 0,
  int startOtuRunDays = 1,
  double startOtuRunPrior = 0,
  double startOtuEarlierDays = 0,
}) {
  return domain.DivePlan(
    id: 'plan-1',
    name: 'OTU run',
    gfLow: 40,
    gfHigh: 80,
    startOtu: startOtu,
    startOtuRunDays: startOtuRunDays,
    startOtuRunPrior: startOtuRunPrior,
    startOtuEarlierDays: startOtuEarlierDays,
    tanks: const [
      DiveTank(id: 'back', volume: 12, startPressure: 232, gasMix: _ean32),
    ],
    segments: [
      PlanSegment.travel(
        id: 'descent',
        fromDepth: 0,
        targetDepth: 30,
        tankId: 'back',
        gasMix: _ean32,
        order: 0,
        ratePerMinute: 18,
      ),
      PlanSegment.hold(
        id: 'bottom',
        depth: 30,
        durationMinutes: 25,
        tankId: 'back',
        gasMix: _ean32,
        order: 1,
      ),
    ],
    createdAt: DateTime(2026, 11, 30),
    updatedAt: DateTime(2026, 11, 30),
  );
}

PlanIssue? _otuIssue(domain.DivePlan plan) => _engine
    .compute(plan)
    .issues
    .where((i) => i.type == PlanIssueType.otuHigh)
    .firstOrNull;

void main() {
  test('the default single-day limit is REPEX\'s 850, not 300', () {
    expect(const PlanEngineConfig().otuLimit, OtuRun.singleDayLimit);
    // A dive starting at 300 OTU on its day is nowhere near a warning.
    expect(_otuIssue(_plan(startOtu: 300)), isNull);
  });

  test('a day over 850 warns, against the single-day limit', () {
    final issue = _otuIssue(_plan(startOtu: 840));
    expect(issue, isNotNull);
    expect(issue!.threshold, OtuRun.singleDayLimit);
  });

  test('a seventh liveaboard day stays clear of the run limit', () {
    // Six days of 128 OTU, then two dives on day 7 before this one.
    expect(
      _otuIssue(
        _plan(startOtu: 64, startOtuRunDays: 7, startOtuRunPrior: 6 * 128),
      ),
      isNull,
    );
  });

  test('a run over the REPEX total for its length warns against it', () {
    // 1280 on the first day and 100 on this one: the dive pushes the
    // two-day total past 1400 while the day itself stays under 850.
    final issue = _otuIssue(
      _plan(startOtu: 100, startOtuRunDays: 2, startOtuRunPrior: 1280),
    );
    expect(issue, isNotNull);
    expect(issue!.threshold, OtuRun.limitForDays(2));
  });

  test('carried OTU from yesterday evening is not today\'s', () {
    // 500 from 20:00 yesterday is in the 24-hour carry, but on another day.
    expect(
      _otuIssue(
        _plan(startOtu: 500, startOtuRunDays: 2, startOtuEarlierDays: 500),
      ),
      isNull,
    );
  });

  test('the earlier days of a run do not count toward the day\'s 850', () {
    // 800 on day 1 and nothing yet today: the day stays far below 850.
    expect(_otuIssue(_plan(startOtuRunDays: 2, startOtuRunPrior: 800)), isNull);
  });

  test('over both limits, the warning names the one reached first', () {
    // The run is over its 1400 before the dive starts; the day passes 850
    // only during it.
    final issue = _otuIssue(
      _plan(startOtu: 840, startOtuRunDays: 2, startOtuRunPrior: 1300),
    );
    expect(issue, isNotNull);
    expect(issue!.threshold, OtuRun.limitForDays(2));
    expect(issue.atRuntime, 0);
  });
}
