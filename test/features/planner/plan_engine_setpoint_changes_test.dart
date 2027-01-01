import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/plan_setpoint_changes.dart';

const _diluent = GasMix(o2: 18, he: 45);

DiveTank _tank(String id, GasMix gas, TankRole role) =>
    DiveTank(id: id, volume: 12, startPressure: 200, gasMix: gas, role: role);

/// A 40 m CCR dive on 0.7 / 1.3 bar with the switch at 10 m.
domain.DivePlan _plan({
  domain.PlanMode mode = domain.PlanMode.ccr,
  bool switchOff = false,
  bool switchAtBottom = false,
  double? bottomSetpoint,
}) => domain.DivePlan(
  id: 'sp',
  name: 'Setpoints',
  mode: mode,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  problemSolvingMinutes: 0,
  setpointLow: 0.7,
  setpointHigh: 1.3,
  setpointSwitchDepth: 10,
  setpointSwitchOff: switchOff,
  setpointSwitchAtBottom: switchAtBottom,
  tanks: [
    _tank('dil', _diluent, TankRole.diluent),
    _tank('o2', const GasMix(o2: 100), TankRole.oxygenSupply),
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
    ).copyWith(setpointBar: bottomSetpoint),
  ],
);

const _travelDiluent = GasMix(o2: 21, he: 35);

/// A flat 40 m leg of [minutes] on [tankId]'s diluent and [setpointBar].
PlanSegment _hold(
  String id, {
  required int order,
  required int minutes,
  String tankId = 'dil',
  double? setpointBar,
}) => PlanSegment.hold(
  id: id,
  depth: 40,
  durationMinutes: minutes,
  tankId: tankId,
  gasMix: tankId == 'dil' ? _diluent : _travelDiluent,
  order: order,
).copyWith(setpointBar: setpointBar);

/// [_plan]'s descent, then [holds].
domain.DivePlan _planWith(
  List<PlanSegment> holds, {
  int gasSwitchStopSeconds = 0,
}) {
  final plan = _plan();
  return plan.copyWith(
    gasSwitchStopSeconds: gasSwitchStopSeconds,
    tanks: [...plan.tanks, _tank('dil2', _travelDiluent, TankRole.diluent)],
    segments: [plan.segments.first, ...holds],
  );
}

void main() {
  const engine = PlanEngine();

  test(
    'bottom mode ignores a shallower descent and returns at its own depth',
    () {
      final base = _plan().copyWith(
        setpointSwitchAtBottom: true,
        setpointSwitchDepth: 5,
        segments: [
          PlanSegment.travel(
            id: 'shallow-descent',
            fromDepth: 0,
            targetDepth: 12,
            tankId: 'dil',
            gasMix: _diluent,
            order: 0,
            ratePerMinute: 20,
          ),
          _hold('shallow', order: 1, minutes: 5).copyWith(targetDepth: 12),
          PlanSegment.travel(
            id: 'deep-descent',
            fromDepth: 12,
            targetDepth: 40,
            tankId: 'dil',
            gasMix: _diluent,
            order: 2,
            ratePerMinute: 20,
          ),
          _hold('deep', order: 3, minutes: 10),
          PlanSegment.travel(
            id: 'return',
            fromDepth: 40,
            targetDepth: 0,
            tankId: 'dil',
            gasMix: _diluent,
            order: 4,
            ratePerMinute: 10,
          ),
        ],
      );

      final outcome = engine.compute(base);
      expect(outcome.setpointChanges.map((c) => c.setpointBar), [1.3, 0.7]);
      expect(outcome.setpointChanges.first.depthMeters, 40);
      expect(outcome.setpointChanges.last.depthMeters, 5);

      final selected = base.copyWith(setpointSwitchSegmentId: 'shallow');
      final early = engine.compute(selected);
      expect(early.setpointChanges.map((c) => c.depthMeters), [12, 5]);
      expect(early.setpointChanges.map((c) => c.setpointBar), [1.3, 0.7]);
      final explicit = engine.compute(
        selected.copyWith(
          setpointSwitchAtBottom: false,
          segments: [
            selected.segments.first.copyWith(setpointBar: 0.7),
            for (final leg in selected.segments.skip(1).take(3))
              leg.copyWith(setpointBar: 1.3),
            selected.segments.last,
          ],
        ),
      );
      expect(early.runtimeSeconds, explicit.runtimeSeconds);
      expect(early.cnsEnd, closeTo(explicit.cnsEnd, 1e-9));
      expect(early.otuTotal, closeTo(explicit.otuTotal, 1e-9));
      expect(
        early.tissueTimeline.last.$2.compartments.map((t) => t.currentPN2),
        explicit.tissueTimeline.last.$2.compartments.map((t) => t.currentPN2),
      );
      expect(
        early.tissueTimeline.last.$2.compartments.map((t) => t.currentPHe),
        explicit.tissueTimeline.last.$2.compartments.map((t) => t.currentPHe),
      );
      expect(
        ccrSwitchHold(
          selected.copyWith(setpointSwitchSegmentId: 'removed'),
          const PlanEngineConfig(),
        )!.id,
        'deep',
      );
    },
  );

  test('bottom mode matches explicitly segmented setpoint exposure', () {
    final bottom = _plan().copyWith(
      setpointSwitchAtBottom: true,
      setpointSwitchDepth: 5,
      segments: [
        _plan().segments.first,
        _hold('bottom', order: 1, minutes: 20),
        PlanSegment.travel(
          id: 'ascent',
          fromDepth: 40,
          targetDepth: 0,
          tankId: 'dil',
          gasMix: _diluent,
          order: 2,
          ratePerMinute: 10,
        ),
      ],
    );
    final explicit = bottom.copyWith(
      setpointSwitchAtBottom: false,
      segments: [
        bottom.segments[0].copyWith(setpointBar: 0.7),
        bottom.segments[1].copyWith(setpointBar: 1.3),
        PlanSegment.travel(
          id: 'ascent-high',
          fromDepth: 40,
          targetDepth: 5,
          tankId: 'dil',
          gasMix: _diluent,
          order: 2,
          ratePerMinute: 10,
          setpointBar: 1.3,
        ),
        PlanSegment.travel(
          id: 'ascent-low',
          fromDepth: 5,
          targetDepth: 0,
          tankId: 'dil',
          gasMix: _diluent,
          order: 3,
          ratePerMinute: 10,
          setpointBar: 0.7,
        ),
      ],
    );

    final actual = engine.compute(bottom);
    final expected = engine.compute(explicit);
    expect(actual.runtimeSeconds, expected.runtimeSeconds);
    expect(actual.cnsEnd, closeTo(expected.cnsEnd, 1e-9));
    expect(actual.otuTotal, closeTo(expected.otuTotal, 1e-9));
    final actualTissues = actual.tissueTimeline.last.$2;
    final expectedTissues = expected.tissueTimeline.last.$2;
    for (var i = 0; i < actualTissues.compartments.length; i++) {
      expect(
        actualTissues.compartments[i].currentPN2,
        closeTo(expectedTissues.compartments[i].currentPN2, 1e-6),
      );
      expect(
        actualTissues.compartments[i].currentPHe,
        closeTo(expectedTissues.compartments[i].currentPHe, 1e-6),
      );
    }
  });

  test('bottom mode keeps a travel-only split descent low until arrival', () {
    final descent = PlanSegment.travel(
      id: 'split-descent',
      fromDepth: 0,
      targetDepth: 40,
      tankId: 'dil',
      gasMix: _diluent,
      order: 0,
      ratePerMinute: 20,
    ).copyWith(splitAtConfiguredRate: true);
    final plan = _plan().copyWith(
      setpointSwitchAtBottom: true,
      setpointSwitchDepth: 5,
      segments: [descent, _hold('bottom', order: 1, minutes: 10)],
    );

    final outcome = engine.compute(plan);

    expect(outcome.setpointChanges.map((c) => (c.depthMeters, c.setpointBar)), [
      (40.0, 1.3),
      (5.0, 0.7),
    ]);
    expect(outcome.schedule.first.depthMeters, 40);
    expect(outcome.schedule.first.ppO2, closeTo(0.7, 1e-6));
    expect(outcome.schedule[1].depthMeters, 40);
    expect(outcome.schedule[1].ppO2, closeTo(1.3, 1e-6));
  });

  test('the switch depth changes the setpoint going down and coming up', () {
    final outcome = engine.compute(_plan());
    final changes = outcome.setpointChanges;
    expect(changes.map((c) => (c.depthMeters, c.setpointBar)), [
      (10.0, 1.3),
      (10.0, 0.7),
    ]);
    // 10 m down at 20 m/min.
    expect(changes.first.seconds, closeTo(30, 1e-6));
    expect(changes.last.seconds, greaterThan(25 * 60));
    expect(changes.last.seconds, lessThan(outcome.runtimeSeconds));
  });

  test('the table marks the line each change falls in', () {
    final outcome = engine.compute(_plan());
    final marked = setpointChangesByRow(
      outcome.schedule,
      outcome.setpointChanges,
    );
    expect(marked[0], 1.3);
    final up = marked.entries.singleWhere((e) => e.key > 0);
    expect(up.value, 0.7);
    expect(outcome.schedule[up.key].depthMeters, lessThanOrEqualTo(10));
  });

  test('a leg on its own setpoint changes it there', () {
    final outcome = engine.compute(_plan(bottomSetpoint: 1.1));
    expect(outcome.setpointChanges.map((c) => (c.depthMeters, c.setpointBar)), [
      (10.0, 1.3),
      (40.0, 1.1),
      (40.0, 1.3),
      (10.0, 0.7),
    ]);
  });

  test('a diluent switch stop between two legs on one setpoint adds none', () {
    final outcome = engine.compute(
      _planWith(gasSwitchStopSeconds: 300, [
        _hold('first', order: 1, minutes: 10, setpointBar: 1.1),
        _hold(
          'second',
          order: 2,
          minutes: 10,
          tankId: 'dil2',
          setpointBar: 1.1,
        ),
      ]),
    );
    expect(outcome.setpointChanges.map((c) => (c.depthMeters, c.setpointBar)), [
      (10.0, 1.3),
      (40.0, 1.1),
      (40.0, 1.3),
      (10.0, 0.7),
    ]);
    // The stop's own line reads the setpoint it is on.
    final stop = outcome.schedule[2];
    expect(stop.durationSeconds, 300);
    expect(stop.ppO2, closeTo(1.1, 1e-6));
  });

  test('a zero-minute leg marks its own line, not the one after it', () {
    final outcome = engine.compute(
      _planWith([
        _hold('first', order: 1, minutes: 10),
        _hold('instant', order: 2, minutes: 0, setpointBar: 1.1),
        _hold('last', order: 3, minutes: 10),
      ]),
    );
    final marked = setpointChangesByRow(
      outcome.schedule,
      outcome.setpointChanges,
    );
    expect(outcome.schedule[2].durationSeconds, 0);
    expect(marked[2], 1.1);
    expect(marked[3], 1.3);
  });

  test('a zero-minute last leg marks its own line', () {
    final outcome = engine.compute(
      _planWith([
        _hold('first', order: 1, minutes: 10),
        _hold('instant', order: 2, minutes: 0, setpointBar: 1.1),
      ]),
    );
    final marked = setpointChangesByRow(
      outcome.schedule,
      outcome.setpointChanges,
    );
    expect(marked[2], 1.1);
  });

  // An ascent that ends exactly on the switch depth is on the high setpoint
  // all the way: the change belongs to the leg after it (#6021 review).
  test('an authored ascent to the switch depth reads the high setpoint', () {
    final outcome = engine.compute(
      _planWith([
        _hold('bottom', order: 1, minutes: 10),
        PlanSegment.travel(
          id: 'up',
          fromDepth: 40,
          targetDepth: 10,
          tankId: 'dil',
          gasMix: _diluent,
          order: 2,
          ratePerMinute: 9,
        ),
        PlanSegment.hold(
          id: 'stop',
          depth: 10,
          durationMinutes: 5,
          tankId: 'dil',
          gasMix: _diluent,
          order: 3,
        ),
      ]),
    );
    expect(outcome.schedule.take(4).map((r) => (r.depthMeters, r.ppO2)), [
      (40.0, 1.3),
      (40.0, 1.3),
      (10.0, 1.3),
      (10.0, 0.7),
    ]);
    expect(setpointChangesByRow(outcome.schedule, outcome.setpointChanges), {
      0: 1.3,
      3: 0.7,
    });
  });

  test('a descent to the switch depth reads the low setpoint', () {
    final plan = _plan();
    final outcome = engine.compute(
      plan.copyWith(
        segments: [
          PlanSegment.travel(
            id: 'part',
            fromDepth: 0,
            targetDepth: 10,
            tankId: 'dil',
            gasMix: _diluent,
            order: 0,
            ratePerMinute: 20,
          ),
          PlanSegment.travel(
            id: 'rest',
            fromDepth: 10,
            targetDepth: 40,
            tankId: 'dil',
            gasMix: _diluent,
            order: 1,
            ratePerMinute: 20,
          ),
        ],
      ),
    );
    expect(outcome.schedule.take(2).map((r) => r.ppO2), [0.7, 1.3]);
  });

  test('with the switch off the setpoint never changes', () {
    expect(engine.compute(_plan(switchOff: true)).setpointChanges, isEmpty);
  });

  test('open circuit has no setpoint', () {
    expect(
      engine.compute(_plan(mode: domain.PlanMode.oc)).setpointChanges,
      isEmpty,
    );
  });
}
