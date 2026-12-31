import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/schedule_policy.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';

DivePlan _plan({
  double sacBottom = 15.0,
  double? sacDeco,
  double? sacStressed,
  List<PlanSegment> segments = const [],
}) {
  return DivePlan(
    id: 'p1',
    name: 'Test plan',
    gfLow: 50,
    gfHigh: 80,
    sacBottom: sacBottom,
    sacDeco: sacDeco,
    sacStressed: sacStressed,
    segments: segments,
    createdAt: DateTime(2026, 7, 5),
    updatedAt: DateTime(2026, 7, 5),
  );
}

void main() {
  group('DivePlan', () {
    test('SAC defaults derive from bottom SAC', () {
      final plan = _plan(sacBottom: 15.0);
      expect(plan.sacDecoEffective, 15.0);
      expect(plan.sacStressedEffective, closeTo(37.5, 1e-9));
    });

    test('explicit SAC values override the derived defaults', () {
      final plan = _plan(sacBottom: 15.0, sacDeco: 14.0, sacStressed: 40.0);
      expect(plan.sacDecoEffective, 14.0);
      expect(plan.sacStressedEffective, 40.0);
    });

    test('maxDepth spans segment start and end depths', () {
      const gas = GasMix(o2: 21);
      final plan = _plan(
        segments: [
          PlanSegment.travel(
            id: 's1',
            fromDepth: 0,
            targetDepth: 42.0,
            tankId: 't1',
            gasMix: gas,
            ratePerMinute: 18.0,
          ),
          PlanSegment.hold(
            id: 's2',
            depth: 42.0,
            durationMinutes: 20,
            tankId: 't1',
            gasMix: gas,
          ),
        ],
      );
      expect(plan.maxDepth, 42.0);
      expect(_plan().maxDepth, 0.0);
    });

    test('copyWith clear-flags null out nullable fields', () {
      final plan = _plan().copyWith(
        airBreaks: const AirBreakPolicy(),
        surfaceInterval: const Duration(hours: 1),
        sourceDiveId: 'dive-1',
      );
      expect(plan.airBreaks, isNotNull);
      final cleared = plan.copyWith(
        clearAirBreaks: true,
        clearSurfaceInterval: true,
        clearSourceDiveId: true,
      );
      expect(cleared.airBreaks, isNull);
      expect(cleared.surfaceInterval, isNull);
      expect(cleared.sourceDiveId, isNull);
      // Untouched fields survive.
      expect(cleared.name, 'Test plan');
      expect(cleared.gfHigh, 80);
    });

    test('copyWith carries every field through', () {
      const gas = GasMix(o2: 32);
      const tank = DiveTank(id: 't1', volume: 11.1, gasMix: gas);
      final segment = PlanSegment.hold(
        id: 's1',
        depth: 30,
        durationMinutes: 20,
        tankId: 't1',
        gasMix: gas,
      );
      final updated = _plan().copyWith(
        id: 'p2',
        name: 'Renamed',
        notes: 'notes',
        siteId: 'site-1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 2),
        mode: PlanMode.ccr,
        altitude: 1500.0,
        waterType: WaterType.fresh,
        salinityPpt: 18.0,
        gfLow: 35,
        gfHigh: 75,
        descentRate: 20.0,
        ascentRate: 10.0,
        lastStopDepth: 6.0,
        gasSwitchStopSeconds: 60,
        airBreaks: const AirBreakPolicy(o2Seconds: 900, breakSeconds: 300),
        sacBottom: 16.0,
        sacDeco: 12.0,
        sacStressed: 40.0,
        reservePressure: 60.0,
        surfaceInterval: const Duration(hours: 2),
        sourceDiveId: 'src',
        linkedDiveId: 'link',
        setpointLow: 0.7,
        setpointHigh: 1.4,
        setpointSwitchDepth: 12.0,
        deviationDepthDelta: 6.0,
        deviationTimeMinutes: 10,
        turnPressureRule: TurnPressureRule.thirds,
        turnPressureFraction: 0.4,
        sacFactor: 3.0,
        problemSolvingMinutes: 4,
        ppO2Bottom: 1.3,
        ppO2Deco: 1.5,
        bestMixEndMeters: 28.0,
        o2Narcotic: false,
        segments: [segment],
        tanks: const [tank],
      );

      expect(updated.id, 'p2');
      expect(updated.name, 'Renamed');
      expect(updated.notes, 'notes');
      expect(updated.siteId, 'site-1');
      expect(updated.createdAt, DateTime(2026, 1, 1));
      expect(updated.updatedAt, DateTime(2026, 1, 2));
      expect(updated.mode, PlanMode.ccr);
      expect(updated.altitude, 1500.0);
      expect(updated.waterType, WaterType.fresh);
      expect(updated.salinityPpt, 18.0);
      expect(updated.gfLow, 35);
      expect(updated.gfHigh, 75);
      expect(updated.descentRate, 20.0);
      expect(updated.ascentRate, 10.0);
      expect(updated.lastStopDepth, 6.0);
      expect(updated.gasSwitchStopSeconds, 60);
      expect(updated.airBreaks?.o2Seconds, 900);
      expect(updated.sacBottom, 16.0);
      expect(updated.sacDeco, 12.0);
      expect(updated.sacStressed, 40.0);
      expect(updated.reservePressure, 60.0);
      expect(updated.surfaceInterval, const Duration(hours: 2));
      expect(updated.sourceDiveId, 'src');
      expect(updated.linkedDiveId, 'link');
      expect(updated.setpointLow, 0.7);
      expect(updated.setpointHigh, 1.4);
      expect(updated.setpointSwitchDepth, 12.0);
      expect(updated.setpointSwitchOff, isFalse);
      expect(
        updated.copyWith(setpointSwitchOff: true).setpointSwitchOff,
        isTrue,
      );
      expect(
        updated.copyWith(setpointSwitchOff: true).props,
        isNot(equals(updated.props)),
      );
      expect(updated.deviationDepthDelta, 6.0);
      expect(updated.deviationTimeMinutes, 10);
      expect(updated.turnPressureRule, TurnPressureRule.thirds);
      expect(updated.turnPressureFraction, 0.4);
      expect(updated.sacFactor, 3.0);
      expect(updated.problemSolvingMinutes, 4);
      expect(updated.ppO2Bottom, 1.3);
      expect(updated.ppO2Deco, 1.5);
      expect(updated.bestMixEndMeters, 28.0);
      expect(updated.o2Narcotic, false);
      expect(updated.segments, [segment]);
      expect(updated.tanks, const [tank]);
    });

    test('every clear-flag nulls its field', () {
      final full = _plan().copyWith(
        siteId: 'site',
        altitude: 100,
        waterType: WaterType.salt,
        salinityPpt: 22.0,
        airBreaks: const AirBreakPolicy(),
        sacDeco: 12,
        sacStressed: 40,
        surfaceInterval: const Duration(hours: 1),
        sourceDiveId: 'src',
        linkedDiveId: 'link',
        setpointLow: 0.7,
        setpointHigh: 1.3,
        setpointSwitchDepth: 10,
        turnPressureRule: TurnPressureRule.halves,
        turnPressureFraction: 0.5,
        ppO2Bottom: 1.3,
        ppO2Deco: 1.5,
        o2Narcotic: false,
      );
      final cleared = full.copyWith(
        clearSiteId: true,
        clearAltitude: true,
        clearWaterType: true,
        clearSalinityPpt: true,
        clearAirBreaks: true,
        clearSacDeco: true,
        clearSacStressed: true,
        clearSurfaceInterval: true,
        clearSourceDiveId: true,
        clearLinkedDiveId: true,
        clearSetpointLow: true,
        clearSetpointHigh: true,
        clearSetpointSwitchDepth: true,
        clearTurnPressureRule: true,
        clearTurnPressureFraction: true,
        clearPpO2Bottom: true,
        clearPpO2Deco: true,
        clearO2Narcotic: true,
      );
      expect(cleared.siteId, isNull);
      expect(cleared.altitude, isNull);
      expect(cleared.waterType, isNull);
      expect(cleared.salinityPpt, isNull);
      expect(cleared.airBreaks, isNull);
      expect(cleared.sacDeco, isNull);
      expect(cleared.sacStressed, isNull);
      expect(cleared.surfaceInterval, isNull);
      expect(cleared.sourceDiveId, isNull);
      expect(cleared.linkedDiveId, isNull);
      expect(cleared.setpointLow, isNull);
      expect(cleared.setpointHigh, isNull);
      expect(cleared.setpointSwitchDepth, isNull);
      expect(cleared.turnPressureRule, isNull);
      expect(cleared.turnPressureFraction, isNull);
      expect(cleared.ppO2Bottom, isNull);
      expect(cleared.ppO2Deco, isNull);
      expect(cleared.o2Narcotic, isNull);
    });

    test('gas options are unset by default, following Settings (#3552)', () {
      final plan = _plan();
      expect(plan.sacFactor, isNull);
      expect(plan.problemSolvingMinutes, isNull);
      expect(plan.ppO2Bottom, isNull);
      expect(plan.ppO2Deco, isNull);
      expect(plan.bestMixEndMeters, isNull);
      expect(plan.o2Narcotic, isNull);
    });

    test('equality tracks props', () {
      expect(_plan(), equals(_plan()));
      expect(_plan().hashCode, _plan().hashCode);
      expect(_plan(sacBottom: 15.0), isNot(equals(_plan(sacBottom: 16.0))));
    });
  });

  group('DivePlanSummary', () {
    DivePlanSummary summary({String name = 'Reef'}) => DivePlanSummary(
      id: 'p1',
      name: name,
      updatedAt: DateTime(2026, 7, 5),
      maxDepth: 30,
      runtimeSeconds: 2700,
      ttsSeconds: 300,
      mode: PlanMode.oc,
    );

    test('equality tracks props', () {
      expect(summary(), equals(summary()));
      expect(summary().hashCode, summary().hashCode);
      expect(summary(), isNot(equals(summary(name: 'Wreck'))));
      expect(summary().props, hasLength(16));
    });

    test('the printed runtime is a difference (#5240)', () {
      final printed = DivePlanSummary(
        id: 'p',
        name: 'n',
        updatedAt: DateTime(2026),
        runtimeSeconds: 666,
        printedRuntimeMinutes: 12,
      );
      final unstored = DivePlanSummary(
        id: 'p',
        name: 'n',
        updatedAt: DateTime(2026),
        runtimeSeconds: 666,
      );
      expect(printed, isNot(equals(unstored)));
    });

    test('a link to a dive no longer in the log is a difference', () {
      final linked = DivePlanSummary(
        id: 'p',
        name: 'n',
        updatedAt: DateTime(2026),
        linkedDiveId: 'd',
      );
      final gone = DivePlanSummary(
        id: 'p',
        name: 'n',
        updatedAt: DateTime(2026),
        linkedDiveId: 'd',
        linkedDiveExists: false,
      );
      expect(linked.linkedDiveExists, isTrue);
      expect(linked, isNot(equals(gone)));
    });

    test('mode defaults to open circuit', () {
      final s = DivePlanSummary(id: 'p', name: 'n', updatedAt: DateTime(2026));
      expect(s.mode, PlanMode.oc);
    });
  });
}
