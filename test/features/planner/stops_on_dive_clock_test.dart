import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';

/// Issue #5160: planned stops end on whole minutes of the dive, so the leave
/// times the runtime table prints are the real ones.

const _air = GasMix(o2: 21);

/// 40 m for 25 min on air, descending at 18 m/min: the bottom ends at
/// 27′13″, 13 s past a minute.
domain.DivePlan _plan(domain.PlanMode mode, List<DiveTank> extra) =>
    domain.DivePlan(
      id: 'clock',
      name: 'clock',
      mode: mode,
      gfLow: 50,
      gfHigh: 85,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      tanks: [
        DiveTank(
          id: 'main',
          volume: 11.1,
          startPressure: 200,
          gasMix: _air,
          role: mode == domain.PlanMode.ccr
              ? TankRole.diluent
              : TankRole.backGas,
        ),
        ...extra,
      ],
      segments: [
        PlanSegment.travel(
          id: 'down',
          fromDepth: 0,
          targetDepth: 40,
          ratePerMinute: 18,
          tankId: 'main',
          gasMix: _air,
          order: 0,
        ),
        PlanSegment.hold(
          id: 'bottom',
          depth: 40,
          durationMinutes: 25,
          tankId: 'main',
          gasMix: _air,
          order: 1,
        ),
      ],
    );

void main() {
  test('every planned stop leaves on a whole minute of the dive', () {
    final outcome = const PlanEngine().compute(
      _plan(domain.PlanMode.oc, const [
        DiveTank(
          id: 'ean50',
          volume: 7,
          startPressure: 200,
          gasMix: GasMix(o2: 50),
          role: TankRole.deco,
        ),
      ]),
    );
    expect((outcome.runtimeSeconds - outcome.ttsAtBottom) % 60, isNot(0));

    final held = outcome.stops.where((stop) => !stop.isGasSwitchOnly);
    expect(held, isNotEmpty);
    for (final stop in held) {
      expect(
        (stop.arrivalRuntimeSeconds + stop.durationSeconds) % 60,
        0,
        reason: 'the ${stop.depthMeters} m stop',
      );
    }
  });

  test('a plan that starts mid-dive snaps its stops to the dive clock', () {
    // Issue #5187: a Dive Lab what-if re-plans from a branch point, so the
    // plan's own clock starts at the dive's runtime there, not at zero.
    const clockStart = 13;
    final outcome = const PlanEngine().compute(
      _plan(domain.PlanMode.oc, const []),
      clockStartSeconds: clockStart,
    );

    final held = outcome.stops.where((stop) => !stop.isGasSwitchOnly);
    expect(held, isNotEmpty);
    for (final stop in held) {
      expect(
        (clockStart + stop.arrivalRuntimeSeconds + stop.durationSeconds) % 60,
        0,
        reason: 'the ${stop.depthMeters} m stop',
      );
    }
  });

  test('the worst-case bailout stops leave on whole minutes of the dive', () {
    final bailout = const BailoutSolver().solve(
      _plan(domain.PlanMode.ccr, const [
        DiveTank(
          id: 'bo',
          volume: 11.1,
          startPressure: 200,
          gasMix: _air,
          role: TankRole.bailout,
        ),
      ]),
    )!;
    expect(bailout.worstCase.runtimeSeconds % 60, isNot(0));

    final held = bailout.ocStops.where((stop) => !stop.isGasSwitchOnly);
    expect(held, isNotEmpty);
    for (final stop in held) {
      expect(
        (stop.arrivalRuntimeSeconds + stop.durationSeconds) % 60,
        0,
        reason: 'the ${stop.depthMeters} m stop',
      );
    }
  });

  test('a switch stop keeps its time and the next stop ends on the minute', () {
    final outcome =
        const PlanEngine(
          config: PlanEngineConfig(gasSwitchStopSeconds: 60),
        ).compute(
          _plan(domain.PlanMode.oc, const [
            DiveTank(
              id: 'ean50',
              volume: 7,
              startPressure: 200,
              gasMix: GasMix(o2: 50),
              role: TankRole.deco,
            ),
          ]),
        );

    final index = outcome.stops.indexWhere((stop) => stop.isGasSwitchOnly);
    expect(index, isNot(-1));
    expect(outcome.stops[index].durationSeconds, 60);
    final next = outcome.stops[index + 1];
    expect((next.arrivalRuntimeSeconds + next.durationSeconds) % 60, 0);
  });

  test('the runtime table prints each stop at the minute it is left', () {
    // Air only: no gas switch on the way up to the first stop.
    final outcome = const PlanEngine().compute(
      _plan(domain.PlanMode.oc, const []),
    );

    final stopLines = scheduleLines(
      outcome.schedule,
    ).where((line) => line.row.kind == PlanScheduleRowKind.stop);
    expect(stopLines, isNotEmpty);
    for (final line in stopLines) {
      expect(
        line.runtimeMinutes * 60,
        line.row.runtimeSeconds,
        reason: 'the ${line.row.depthMeters} m stop',
      );
    }
  });

  test('a first stop of seconds prints the minute it is left too', () {
    // #5929: a first stop can end within the minute the leg to it rounds up
    // to. Every dive here owes stops; some of them open with such a stop.
    var shortFirstStops = 0;
    for (var depth = 24; depth <= 45; depth += 3) {
      for (var minutes = 14; minutes <= 40; minutes += 2) {
        final base = _plan(domain.PlanMode.oc, const []);
        final outcome = const PlanEngine().compute(
          base.copyWith(
            gfLow: 30,
            gfHigh: 70,
            segments: [
              PlanSegment.travel(
                id: 'down',
                fromDepth: 0,
                targetDepth: depth.toDouble(),
                ratePerMinute: 18,
                tankId: 'main',
                gasMix: _air,
                order: 0,
              ),
              PlanSegment.hold(
                id: 'bottom',
                depth: depth.toDouble(),
                durationMinutes: minutes,
                tankId: 'main',
                gasMix: _air,
                order: 1,
              ),
            ],
          ),
        );
        if (outcome.stops.isEmpty) continue;
        if (outcome.stops.first.durationSeconds <= 30) shortFirstStops++;
        for (final line in scheduleLines(outcome.schedule)) {
          if (line.row.kind != PlanScheduleRowKind.stop) continue;
          expect(
            line.runtimeMinutes * 60,
            line.row.runtimeSeconds,
            reason:
                '$depth m for $minutes min, the ${line.row.depthMeters} m stop',
          );
        }
      }
    }
    expect(shortFirstStops, greaterThan(0));
  });

  test('a level held before the computed stops prints when it ends', () {
    // The leg from an authored level to the first computed stop can be
    // shorter than a minute, which leaves the two stops little room.
    var sharedLegs = 0;
    for (final holdDepth in [9.0, 12.0]) {
      for (
        var bottomSeconds = 1080;
        bottomSeconds <= 1980;
        bottomSeconds += 50
      ) {
        PlanSegment segment(String id, double depth, int seconds, int order) =>
            PlanSegment(
              id: id,
              targetDepth: depth,
              durationSeconds: seconds,
              tankId: 'main',
              gasMix: _air,
              order: order,
            );
        final outcome = const PlanEngine().compute(
          _plan(domain.PlanMode.oc, const []).copyWith(
            gfLow: 30,
            gfHigh: 70,
            segments: [
              segment('down', 30, 100, 0),
              segment('bottom', 30, bottomSeconds, 1),
              segment('up', holdDepth, 140, 2),
              segment('hold', holdDepth, 300, 3),
            ],
          ),
        );
        expect(outcome.stops, isNotEmpty);
        final lines = scheduleLines(outcome.schedule);
        final reason = '$holdDepth m after $bottomSeconds s';
        expect(
          lines[3].runtimeMinutes,
          ScheduleLine.minutesOf(lines[3].row.runtimeSeconds),
          reason: reason,
        );
        for (final line in lines.skip(4)) {
          if (line.row.kind != PlanScheduleRowKind.stop) continue;
          expect(
            line.runtimeMinutes * 60,
            line.row.runtimeSeconds,
            reason: '$reason, the ${line.row.depthMeters} m stop',
          );
        }
        if (lines[4].durationMinutes == 0) sharedLegs++;
      }
    }
    expect(sharedLegs, greaterThan(0));
  });
}
