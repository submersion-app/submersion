import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/esot_dose.dart';
import 'package:submersion/core/deco/entities/esot_run.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

/// The planner's ESOT (DMAC 35) total and warnings (#5254).

const _engine = PlanEngine();
const _air = GasMix(o2: 21);
const _ean40 = GasMix(o2: 40);

DateTime _day(int d) => DateTime.utc(2026, 3, d);

domain.DivePlan _plan({
  GasMix gas = _ean40,
  double depth = 24,
  int minutes = 120,
  EsotDose startEsot = EsotDose.zero,
  EsotRun? startEsotRun,
  DateTime? start,
}) {
  return domain.DivePlan(
    id: 'plan-1',
    name: 'ESOT',
    gfLow: 40,
    gfHigh: 80,
    startDateTime: start,
    startEsot: startEsot,
    startEsotRun: startEsotRun,
    tanks: [DiveTank(id: 'back', volume: 24, startPressure: 232, gasMix: gas)],
    segments: [
      PlanSegment.travel(
        id: 'descent',
        fromDepth: 0,
        targetDepth: depth,
        tankId: 'back',
        gasMix: gas,
        order: 0,
        ratePerMinute: 18,
      ),
      PlanSegment.hold(
        id: 'bottom',
        depth: depth,
        durationMinutes: minutes,
        tankId: 'back',
        gasMix: gas,
        order: 1,
      ),
    ],
    createdAt: DateTime(2026, 11, 30),
    updatedAt: DateTime(2026, 11, 30),
  );
}

List<PlanIssue> _esotIssues(PlanOutcome outcome) => outcome.issues
    .where(
      (i) =>
          i.type == PlanIssueType.esotHigh || i.type == PlanIssueType.esotRun,
    )
    .toList();

void main() {
  test('a 24 m EAN40 dive of 120 minutes adds its ESOT', () {
    final outcome = _engine.compute(_plan());
    // About 1.37 bar for two hours, plus the descent and the ascent.
    expect(outcome.esotTotal, greaterThan(240));
    expect(outcome.esotTotal, lessThan(290));
    expect(
      outcome.esotTotal,
      greaterThan(EsotCalculator.esotForSegment(1.3, 120 * 60)),
    );
    expect(_esotIssues(outcome), isEmpty);
  });

  test('the total includes the dose carried in', () {
    final fresh = _engine.compute(_plan(minutes: 30));
    final carried = _engine.compute(
      _plan(
        minutes: 30,
        startEsot: const EsotDose(dose: 100, exposureHours: 1),
      ),
    );
    expect(carried.esotTotal, closeTo(fresh.esotTotal + 100, 1e-6));
  });

  test('a carried dose over the day 2 cap warns with an onset', () {
    final outcome = _engine.compute(
      _plan(
        minutes: 100,
        start: _day(2).add(const Duration(hours: 9)),
        startEsot: const EsotDose(dose: 300, exposureHours: 2),
        startEsotRun: EsotRun(
          countedDays: [_day(1)],
          highestDose: 300,
        ).asOf(_day(2)),
      ),
    );
    final issue = _esotIssues(outcome).single;
    expect(issue.type, PlanIssueType.esotHigh);
    expect(issue.severity, PlanIssueSeverity.warning);
    expect(issue.threshold, 500);
    expect(issue.value, closeTo(outcome.esotTotal, 1e-6));
    expect(issue.atRuntime, isNotNull);
    expect(issue.atRuntime, greaterThan(0));
    expect(issue.atRuntime, lessThan(outcome.runtimeSeconds));
  });

  test('a run whose highest day allows fewer days warns', () {
    // A 480 day allows 5; this is the sixth.
    final outcome = _engine.compute(
      _plan(
        minutes: 20,
        start: _day(6).add(const Duration(hours: 9)),
        startEsotRun: EsotRun(
          countedDays: [for (var d = 1; d <= 5; d++) _day(d)],
          highestDose: 480,
        ).asOf(_day(6)),
      ),
    );
    final issue = _esotIssues(outcome).single;
    expect(issue.type, PlanIssueType.esotRun);
    expect(issue.severity, PlanIssueSeverity.warning);
    expect(issue.value, 6);
    expect(issue.threshold, 5);
  });

  test('an eighth day on light doses is an info note, not a warning', () {
    final outcome = _engine.compute(
      _plan(
        minutes: 20,
        start: _day(8).add(const Duration(hours: 9)),
        startEsotRun: EsotRun(
          countedDays: [for (var d = 1; d <= 7; d++) _day(d)],
          highestDose: 200,
        ).asOf(_day(8)),
      ),
    );
    final issue = _esotIssues(outcome).single;
    expect(issue.type, PlanIssueType.esotRun);
    expect(issue.severity, PlanIssueSeverity.info);
  });

  test('an air dive on a rest day does not grow the run', () {
    final outcome = _engine.compute(
      _plan(
        gas: _air,
        depth: 15,
        minutes: 30,
        start: _day(8).add(const Duration(hours: 9)),
        startEsotRun: EsotRun(
          countedDays: [for (var d = 1; d <= 7; d++) _day(d)],
          highestDose: 200,
        ).asOf(_day(8)),
      ),
    );
    expect(_esotIssues(outcome), isEmpty);
  });

  test('a night dive across midnight counts both days', () {
    // Day 5 of a run: the dive from 23:20 runs into day 6, where the cap
    // falls from 500 to 450, and it surfaces between the two.
    final outcome = _engine.compute(
      _plan(
        minutes: 60,
        start: _day(5).add(const Duration(hours: 23, minutes: 20)),
        startEsot: const EsotDose(dose: 340, exposureHours: 2),
        startEsotRun: EsotRun(
          countedDays: [for (var d = 1; d <= 4; d++) _day(d)],
          highestDose: 300,
        ).asOf(_day(5)),
      ),
    );
    final issue = _esotIssues(outcome).single;
    expect(issue.type, PlanIssueType.esotHigh);
    // Day 6 caps at 450, not day 5's 500.
    expect(issue.threshold, 450);
  });

  test('an undated plan with no run is day one and never throws', () {
    final outcome = _engine.compute(
      _plan(
        minutes: 20,
        startEsot: const EsotDose(dose: 100, exposureHours: 1),
      ),
    );
    expect(_esotIssues(outcome), isEmpty);
  });

  test('an undated plan over 660 warns against the day one cap', () {
    final outcome = _engine.compute(
      _plan(startEsot: const EsotDose(dose: 500, exposureHours: 2)),
    );
    final issue = _esotIssues(outcome).single;
    expect(issue.type, PlanIssueType.esotHigh);
    expect(issue.threshold, 660);
  });

  test('OTU is unchanged by the ESOT inputs', () {
    final plain = _engine.compute(_plan());
    final carried = _engine.compute(
      _plan(startEsot: const EsotDose(dose: 500, exposureHours: 2)),
    );
    expect(carried.otuTotal, plain.otuTotal);
    expect(
      carried.issues.where((i) => i.type == PlanIssueType.otuHigh).length,
      plain.issues.where((i) => i.type == PlanIssueType.otuHigh).length,
    );
  });
}
