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

Future<void> _pump(WidgetTester tester, domain.PlanMode mode) =>
    _pumpPlan(tester, _plan(mode));

const _air = GasMix(o2: 21);

/// A CCR dive on air diluent to 18 m for 10 min, with [ascent] after it.
domain.DivePlan _shallow(List<PlanSegment> ascent) =>
    _plan(domain.PlanMode.ccr).copyWith(
      tanks: const [
        DiveTank(
          id: 'dil',
          volume: 3,
          startPressure: 200,
          gasMix: _air,
          role: TankRole.diluent,
        ),
      ],
      segments: [
        PlanSegment.travel(
          id: 'descent',
          fromDepth: 0,
          targetDepth: 18,
          tankId: 'dil',
          gasMix: _air,
          order: 0,
          ratePerMinute: 18,
        ),
        PlanSegment.hold(
          id: 'bottom',
          depth: 18,
          durationMinutes: 10,
          tankId: 'dil',
          gasMix: _air,
          order: 1,
        ),
        ...ascent,
      ],
    );

Future<void> _pumpPlan(
  WidgetTester tester,
  domain.DivePlan plan, {
  Size size = const Size(600, 1200),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      child: SingleChildScrollView(
        child: PlanRuntimeTable(
          outcome: const PlanEngine().compute(plan),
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
    if (RegExp(r'^\d\.\d\d(\n|$)').hasMatch(text.data ?? ''))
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
    // The change to the low setpoint falls on the ascent from 40 m to the
    // 9 m stop, whose ppO2 is read at 40 m, so that line names it.
    expect(highlighted, ['1.30', '1.30\nSP 0.7']);
  });

  // #6021 review: a no-stop ascent is one line, its ppO2 read at the
  // bottom, so the line itself names the setpoint it changes to.
  for (final size in [const Size(390, 900), const Size(1280, 900)]) {
    testWidgets('a no-stop ascent names its new setpoint at ${size.width}', (
      tester,
    ) async {
      await _pumpPlan(tester, _shallow(const []), size: size);
      final highlighted = [
        for (final (text, marked) in _ppO2Cells(tester))
          if (marked) text,
      ];
      expect(highlighted, ['1.30', '1.30\nSP 0.7']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an authored ascent that shows the new setpoint is marked', (
    tester,
  ) async {
    // 12 m to 9 m across the 10 m switch: the line reads 0.70 at its end,
    // so it carries the mark itself, not the stop after it.
    await _pumpPlan(
      tester,
      _shallow([
        PlanSegment.travel(
          id: 'up',
          fromDepth: 18,
          targetDepth: 12,
          tankId: 'dil',
          gasMix: _air,
          order: 2,
          ratePerMinute: 9,
        ),
        PlanSegment.travel(
          id: 'across',
          fromDepth: 12,
          targetDepth: 9,
          tankId: 'dil',
          gasMix: _air,
          order: 3,
          ratePerMinute: 9,
        ),
        PlanSegment.hold(
          id: 'stop',
          depth: 9,
          durationMinutes: 5,
          tankId: 'dil',
          gasMix: _air,
          order: 4,
        ),
      ]),
    );
    expect(_ppO2Cells(tester), [
      ('1.30', true),
      ('1.30', false),
      ('1.30', false),
      ('0.70', true),
      ('0.70', false),
      ('0.70', false),
    ]);
  });

  testWidgets('an authored ascent to the switch depth leaves the mark to the '
      'stop', (tester) async {
    // #6021 review: on its own 1.1 bar at the bottom, then up to the 9 m
    // switch on 1.3 bar. The ascent read 0.70 with "SP 1.3" under it.
    final plan = _shallow([
      PlanSegment.travel(
        id: 'up',
        fromDepth: 18,
        targetDepth: 9,
        tankId: 'dil',
        gasMix: _air,
        order: 2,
        ratePerMinute: 9,
      ),
      PlanSegment.hold(
        id: 'stop',
        depth: 9,
        durationMinutes: 5,
        tankId: 'dil',
        gasMix: _air,
        order: 3,
      ),
    ]).copyWith(setpointSwitchDepth: 9);
    await _pumpPlan(
      tester,
      plan.copyWith(
        segments: [
          for (final s in plan.segments)
            s.id == 'bottom' ? s.copyWith(setpointBar: 1.1) : s,
        ],
      ),
    );
    expect(_ppO2Cells(tester), [
      ('1.30', true),
      ('1.10', true),
      ('1.30', true),
      ('0.70', true),
      ('0.70', false),
    ]);
  });

  testWidgets('open circuit highlights no ppO2', (tester) async {
    await _pump(tester, domain.PlanMode.oc);
    expect(_ppO2Cells(tester).where((c) => c.$2), isEmpty);
  });
}
