import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_series_repository.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/stored_series.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';

import '../../../../helpers/test_database.dart';

const _air = GasMix(o2: 21);

/// 10 m for 10 min, down at 18 m/min and up at 18 m/min: three lines of
/// 33 s, 10 min and 33 s, 11′06″ in all. The table prints 1, 11 and 12, so
/// the plan's printed runtime is 12 while its total rounds to 11 (#5240).
domain.DivePlan _shortLegsPlan({String id = 'p1'}) => domain.DivePlan(
  id: id,
  name: 'Short legs',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  ascentRate: 18,
  tanks: const [
    DiveTank(
      id: 't',
      volume: 12,
      startPressure: 200,
      gasMix: _air,
      role: TankRole.backGas,
    ),
  ],
  segments: [
    PlanSegment.travel(
      id: 'down',
      fromDepth: 0,
      targetDepth: 10,
      ratePerMinute: 18,
      tankId: 't',
      gasMix: _air,
      order: 0,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: 10,
      durationMinutes: 10,
      tankId: 't',
      gasMix: _air,
      order: 1,
    ),
  ],
);

void main() {
  final outcome = const PlanEngine().compute(_shortLegsPlan());

  test('the example prints a minute more than its total rounds to', () {
    // Guards the fixture: without the gap the tests below prove nothing.
    expect(planScheduleMinutes(outcome).runtime, 12);
    expect(printedPlanRuntimeMinutes(outcome.runtimeSeconds), 11);
  });

  test("a summary from an outcome carries the table's runtime", () {
    final summary = PlanSummaryData.fromOutcome(outcome);

    expect(summary.maxDepth, outcome.maxDepth);
    expect(summary.runtimeSeconds, outcome.runtimeSeconds);
    expect(summary.ttsSeconds, outcome.ttsAtBottom);
    expect(summary.printedRuntimeMinutes, 12);
  });

  group('stored', () {
    late DivePlanRepository plans;

    setUp(() async {
      await setUpTestDatabase();
      plans = DivePlanRepository();
    });

    tearDown(tearDownTestDatabase);

    test('the saved plans list reads the stored printed runtime', () async {
      await plans.savePlan(
        _shortLegsPlan(),
        summary: PlanSummaryData.fromOutcome(outcome),
      );

      final row = (await plans.getAllPlanSummaries()).single;

      expect(row.printedRuntimeMinutes, 12);
      expect(row.listedRuntimeMinutes, 12);
      expect((await plans.getPlanSummary('p1'))!.printedRuntimeMinutes, 12);
    });

    test('a duplicate keeps the printed runtime', () async {
      await plans.savePlan(
        _shortLegsPlan(),
        summary: PlanSummaryData.fromOutcome(outcome),
      );

      final copy = await plans.duplicatePlan('p1');

      final rows = await plans.getAllPlanSummaries();
      expect(
        rows.firstWhere((r) => r.id == copy!.id).printedRuntimeMinutes,
        12,
      );
    });

    test('a plan saved before v411 falls back to its rounded total', () async {
      await plans.savePlan(
        _shortLegsPlan(),
        summary: PlanSummaryData(
          maxDepth: outcome.maxDepth,
          runtimeSeconds: outcome.runtimeSeconds,
        ),
      );

      final row = (await plans.getAllPlanSummaries()).single;

      expect(row.printedRuntimeMinutes, isNull);
      expect(row.listedRuntimeMinutes, 11);
    });

    test('a series dive keeps its printed runtime', () async {
      final series = DivePlanSeriesRepository(plans: plans);
      await series.saveSeries(
        StoredSeries(
          id: 's1',
          name: 'Day',
          dives: [
            StoredSeriesDive(
              plan: _shortLegsPlan(id: 'a'),
              summaryMaxDepth: outcome.maxDepth,
              summaryRuntimeSeconds: outcome.runtimeSeconds,
              summaryPrintedRuntimeMinutes: 12,
            ),
          ],
        ),
      );

      final loaded = (await series.getSeries('s1'))!;

      expect(loaded.dives.single.summaryPrintedRuntimeMinutes, 12);
      expect(
        (await plans.getAllPlanSummaries()).single.listedRuntimeMinutes,
        12,
      );
    });
  });

  group('listedRuntimeMinutes', () {
    domain.DivePlanSummary row({int? seconds, int? printed}) =>
        domain.DivePlanSummary(
          id: 'p',
          name: 'p',
          updatedAt: DateTime(2026),
          runtimeSeconds: seconds,
          printedRuntimeMinutes: printed,
        );

    test('prefers the stored printed runtime', () {
      expect(row(seconds: 40, printed: 2).listedRuntimeMinutes, 2);
    });

    test('falls back to the total as one line from the surface', () {
      expect(row(seconds: 40).listedRuntimeMinutes, 1);
    });

    test('is null with no summary', () {
      expect(row().listedRuntimeMinutes, isNull);
    });
  });
}
