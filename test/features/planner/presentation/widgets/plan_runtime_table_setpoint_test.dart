import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_runtime_table.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_app.dart';

const _diluent = GasMix(o2: 18, he: 45);

domain.DivePlan _plan(domain.PlanMode mode) => domain.DivePlan(
  id: 'sp',
  name: 'Setpoints',
  mode: mode,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  problemSolvingMinutes: 0,
  setpointLow: 0.7,
  setpointHigh: 1.3,
  setpointSwitchDepth: 10,
  tanks: const [
    DiveTank(
      id: 'dil',
      volume: 12,
      startPressure: 200,
      gasMix: _diluent,
      role: TankRole.diluent,
    ),
  ],
  segments: [
    PlanSegment.travel(
      id: 'descent',
      fromDepth: 0,
      targetDepth: 40,
      tankId: 'dil',
      gasMix: _diluent,
      order: 0,
      ratePerMinute: 20,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: 40,
      durationMinutes: 20,
      tankId: 'dil',
      gasMix: _diluent,
      order: 1,
    ),
  ],
);

Future<void> _pump(WidgetTester tester, domain.PlanMode mode) async {
  tester.view.physicalSize = const Size(600, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      child: SingleChildScrollView(
        child: PlanRuntimeTable(
          outcome: const PlanEngine().compute(_plan(mode)),
          units: const UnitFormatter(AppSettings()),
          editable: false,
          stopMinimums: const {},
          sharesHover: false,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The ppO2 cells of the table, by text, with whether they are highlighted.
List<(String, bool)> _ppO2Cells(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(find.byType(Text)))
    if (RegExp(r'^\d\.\d\d$').hasMatch(text.data ?? ''))
      (text.data!, text.style?.fontWeight == FontWeight.w600),
];

void main() {
  testWidgets('the ppO2 of a line where the setpoint changes is highlighted', (
    tester,
  ) async {
    await _pump(tester, domain.PlanMode.ccr);
    final highlighted = [
      for (final (text, marked) in _ppO2Cells(tester))
        if (marked) text,
    ];
    expect(highlighted, ['1.30', '0.70']);
    expect(find.textContaining('SP '), findsNothing);
  });

  testWidgets('open circuit highlights no ppO2', (tester) async {
    await _pump(tester, domain.PlanMode.oc);
    expect(_ppO2Cells(tester).where((c) => c.$2), isEmpty);
  });
}
