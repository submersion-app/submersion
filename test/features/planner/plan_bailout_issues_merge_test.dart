import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/presentation/providers/plan_background_results.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';

// The worst-case bailout's gas issues join the plan's warnings (#5425).

const _bailoutIssue = PlanIssue(
  type: PlanIssueType.bailoutReserveViolation,
  severity: PlanIssueSeverity.alert,
  message: 'Bailout cylinder ends below the 50 bar reserve',
  atRuntime: 600,
  tankId: 'bo',
  value: 20,
  threshold: 50,
);

const _air = GasMix(o2: 21, he: 0);

/// A short, clean OC dive: no issues of its own.
PlanOutcome _cleanOutcome() => const PlanEngine().compute(
  domain.DivePlan(
    id: 'p',
    name: 'Clean',
    mode: domain.PlanMode.oc,
    tanks: const [
      DiveTank(
        id: 'bg',
        volume: 12,
        startPressure: 200,
        gasMix: _air,
        role: TankRole.backGas,
      ),
    ],
    segments: [
      PlanSegment.hold(
        id: 's',
        depth: 10,
        durationMinutes: 10,
        tankId: 'bg',
        gasMix: _air,
      ),
    ],
    createdAt: DateTime(2026, 12, 6),
    updatedAt: DateTime(2026, 12, 6),
  ),
);

void main() {
  ProviderContainer container(
    BailoutOutcome? bailout, {
    PlanResultStatus status = PlanResultStatus.current,
  }) => ProviderContainer(
    overrides: [
      planOutcomeProvider.overrideWithValue(_cleanOutcome()),
      selectedContingencyProvider.overrideWithValue(null),
      selectedSeriesIssuesProvider.overrideWithValue(const []),
      planShownBailoutProvider.overrideWithValue(
        PlanResultView(value: bailout, status: status),
      ),
    ],
  );

  test('the clean fixture has no issues of its own', () {
    expect(_cleanOutcome().issues, isEmpty);
  });

  test('a bailout reserve issue is listed with the plan issues', () {
    final c = container(_FakeBailout(const [_bailoutIssue]));
    addTearDown(c.dispose);
    expect(c.read(activePlanOutcomeProvider).issues, [_bailoutIssue]);
  });

  for (final status in [PlanResultStatus.updating, PlanResultStatus.failed]) {
    test(
      'a bailout result for an earlier revision ($status) adds no issues',
      () {
        final c = container(
          _FakeBailout(const [_bailoutIssue]),
          status: status,
        );
        addTearDown(c.dispose);
        expect(c.read(activePlanOutcomeProvider).issues, isEmpty);
      },
    );
  }

  test('no bailout leaves the plan issues as they are', () {
    final c = container(null);
    addTearDown(c.dispose);
    expect(c.read(activePlanOutcomeProvider).issues, isEmpty);
  });
}

/// Only [issues] is read.
class _FakeBailout implements BailoutOutcome {
  _FakeBailout(this.issues);

  @override
  final List<PlanIssue> issues;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
