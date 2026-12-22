import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/presentation/widgets/bailout_gas_figures.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/test_app.dart';

// "Required · Usable (total)" with its explanation (#5425).

const _diluent = GasMix(o2: 18, he: 45);
const _units = UnitFormatter(AppSettings());

BailoutOutcome _outcome() {
  final plan = domain.DivePlan(
    id: 'plan-1',
    name: 'Bailout figures',
    mode: domain.PlanMode.ccr,
    gfLow: 50,
    gfHigh: 80,
    reservePressure: 50,
    tanks: const [
      DiveTank(
        id: 'dil',
        volume: 3.0,
        startPressure: 200,
        gasMix: _diluent,
        role: TankRole.diluent,
      ),
      DiveTank(
        id: 'bo',
        volume: 24.0,
        startPressure: 230,
        gasMix: GasMix(o2: 18, he: 35),
        role: TankRole.bailout,
      ),
    ],
    segments: [
      PlanSegment.travel(
        id: 'seg-1',
        fromDepth: 0,
        targetDepth: 60.0,
        tankId: 'dil',
        gasMix: _diluent,
        ratePerMinute: 18.0,
      ),
      PlanSegment.hold(
        id: 'seg-2',
        depth: 60.0,
        durationMinutes: 10,
        tankId: 'dil',
        gasMix: _diluent,
        order: 1,
      ),
    ],
    createdAt: DateTime(2026, 7, 5),
    updatedAt: DateTime(2026, 7, 5),
  );
  return const BailoutSolver(
    config: PlanEngineConfig(reservePressure: 50),
  ).solve(plan)!;
}

void main() {
  testWidgets('shows required, usable and total', (tester) async {
    final outcome = _outcome();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: BailoutGasFigures(outcome: outcome, units: _units),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Required '), findsOneWidget);
    expect(find.textContaining('Usable '), findsOneWidget);
    expect(find.textContaining('(total '), findsOneWidget);
  });

  testWidgets('the info icon explains the three figures with the reserve', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: BailoutGasFigures(outcome: _outcome(), units: _units),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    expect(find.text('Bailout gas'), findsWidgets);
    expect(find.textContaining('Required', findRichText: true), findsWidgets);
    expect(find.textContaining('Usable', findRichText: true), findsWidgets);
    expect(find.textContaining('Total', findRichText: true), findsWidgets);
    expect(
      find.textContaining('less the 50', findRichText: true),
      findsOneWidget,
    );
  });
}
