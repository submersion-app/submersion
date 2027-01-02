import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/core/deco/entities/breathing_config.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/data/services/plan_engine_settings.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/max_segment_duration.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/plan_setting_groups.dart';
import 'package:submersion/features/planner/domain/services/tissue_seed.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

const _diluent = GasMix(o2: 18, he: 45);

domain.DivePlan _plan({
  double depth = 60,
  int minutes = 25,
  int? gfLow = 50,
  int? gfHigh = 80,
  int? bailoutGfLow,
  int? bailoutGfHigh,
}) => domain.DivePlan(
  id: 'plan-1',
  name: 'Bailout GF',
  mode: domain.PlanMode.ccr,
  gfLow: gfLow,
  gfHigh: gfHigh,
  bailoutGfLow: bailoutGfLow,
  bailoutGfHigh: bailoutGfHigh,
  tanks: const [
    DiveTank(
      id: 'dil',
      volume: 3,
      startPressure: 200,
      gasMix: _diluent,
      role: TankRole.diluent,
    ),
    DiveTank(
      id: 'bo',
      volume: 24,
      startPressure: 230,
      gasMix: GasMix(o2: 18, he: 35),
      role: TankRole.bailout,
    ),
    DiveTank(
      id: 'deco',
      volume: 11.1,
      startPressure: 207,
      gasMix: GasMix(o2: 50),
      role: TankRole.bailout,
    ),
  ],
  segments: [
    PlanSegment.travel(
      id: 'down',
      fromDepth: 0,
      targetDepth: depth,
      tankId: 'dil',
      gasMix: _diluent,
      order: 0,
      ratePerMinute: 18,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: depth,
      durationMinutes: minutes,
      tankId: 'dil',
      gasMix: _diluent,
      order: 1,
    ),
  ],
  createdAt: DateTime(2026, 7, 5),
  updatedAt: DateTime(2026, 7, 5),
);

void main() {
  const solver = BailoutSolver();

  group('PlanEngineConfig.bailoutGf', () {
    test('follows the plan until something sets it', () {
      const config = PlanEngineConfig(gfLow: 50, gfHigh: 85);
      expect(config.resolvedFor(_plan()).bailoutGf, (low: 50, high: 80));
      expect(config.resolvedFor(_plan(gfLow: null, gfHigh: null)).bailoutGf, (
        low: 50,
        high: 85,
      ));
    });

    test("the diver's own pair, and a plan's over it", () {
      const config = PlanEngineConfig(bailoutGfLow: 100, bailoutGfHigh: 100);
      expect(config.resolvedFor(_plan()).bailoutGf, (low: 100, high: 100));
      expect(
        config
            .resolvedFor(_plan(bailoutGfLow: 70, bailoutGfHigh: 90))
            .bailoutGf,
        (low: 70, high: 90),
      );
    });

    test('a low set alone is held to the high it ends up with', () {
      expect(
        const PlanEngineConfig().resolvedFor(_plan(bailoutGfLow: 95)).bailoutGf,
        (low: 80, high: 80),
      );
    });

    test("is never below the plan's own GF low", () {
      const config = PlanEngineConfig();
      ({int low, int high}) of(int? low, int? high) => config
          .resolvedFor(_plan(bailoutGfLow: low, bailoutGfHigh: high))
          .bailoutGf;
      expect(of(30, 90), (low: 50, high: 90));
      expect(of(50, 90), (low: 50, high: 90));
      expect(of(null, 40), (low: 50, high: 50));
      expect(of(20, 30), (low: 50, high: 50));
      // The diver's own pair, under a plan with a higher GF low.
      expect(
        const PlanEngineConfig(
          bailoutGfLow: 60,
          bailoutGfHigh: 90,
        ).resolvedFor(_plan(gfLow: 70)).bailoutGf,
        (low: 70, high: 90),
      );
    });

    test('a plan with its GF high below its GF low', () {
      ({int low, int high}) of(int? low, int? high) => const PlanEngineConfig()
          .resolvedFor(
            _plan(
              gfLow: 50,
              gfHigh: 30,
              bailoutGfLow: low,
              bailoutGfHigh: high,
            ),
          )
          .bailoutGf;
      // Followed as it stands: a high raised to 50 would shorten the ascent.
      expect(of(null, null), (low: 50, high: 30));
      // A pair of its own never goes below the GF low.
      expect(of(20, 40), (low: 50, high: 50));
      expect(of(null, 40), (low: 50, high: 50));
      expect(of(60, null), (low: 50, high: 50));
      expect(of(100, 100), (low: 100, high: 100));
    });

    test('Settings reach it only while the diver has a pair of their own', () {
      const off = AppSettings(gfLow: 40, gfHigh: 70);
      expect(planEngineConfigFromSettings(off).bailoutGf, (low: 40, high: 70));
      final on = off.copyWith(plannerBailoutGfEnabled: true);
      expect(planEngineConfigFromSettings(on).bailoutGf, (low: 100, high: 100));
    });

    test("the diver's own pair is held to the plan's GF low, not to the one "
        'in Settings', () {
      final config = planEngineConfigFromSettings(
        const AppSettings(
          gfLow: 60,
          gfHigh: 85,
          plannerBailoutGfEnabled: true,
          plannerBailoutGfLow: 40,
          plannerBailoutGfHigh: 50,
        ),
      );
      // Raising the pair to the 60 in Settings would shorten the ascent of a
      // plan the diver made more conservative.
      expect(config.resolvedFor(_plan(gfLow: 30)).bailoutGf, (
        low: 40,
        high: 50,
      ));
      expect(config.resolvedFor(_plan(gfLow: 45)).bailoutGf, (
        low: 45,
        high: 50,
      ));
      // A plan that follows Settings has their GF low as its own.
      expect(config.resolvedFor(_plan(gfLow: null)).bailoutGf, (
        low: 60,
        high: 60,
      ));
      expect(config.bailoutGf, (low: 60, high: 60));
    });
  });

  group('BailoutSolver', () {
    test('100/100 ascends faster on less gas, and says so', () {
      final normal = solver.solve(_plan())!;
      final emergency = solver.solve(
        _plan(bailoutGfLow: 100, bailoutGfHigh: 100),
      )!;
      expect(normal.gradientFactors, (low: 50, high: 80));
      expect(emergency.gradientFactors, (low: 100, high: 100));
      expect(
        emergency.worstCase.ttsSeconds,
        lessThan(normal.worstCase.ttsSeconds),
      );
      expect(
        emergency.worstCase.litersRequired,
        lessThan(normal.worstCase.litersRequired),
      );
    });

    test('equals the bailout of a plan dived at that GF', () {
      final own = solver.solve(_plan(bailoutGfLow: 90, bailoutGfHigh: 95))!;
      final whole = solver.solve(_plan(gfLow: 90, gfHigh: 95))!;
      expect(own.worstCase.ttsSeconds, whole.worstCase.ttsSeconds);
      expect(own.worstCase.litersRequired, whole.worstCase.litersRequired);
      expect(own.ceilingTrace, whole.ceilingTrace);
    });

    test('leaves the loop plan alone', () {
      const engine = PlanEngine();
      final plain = engine.compute(_plan());
      final own = engine.compute(_plan(bailoutGfLow: 100, bailoutGfHigh: 100));
      expect(own.runtimeSeconds, plain.runtimeSeconds);
      expect(own.stops, plain.stops);
    });

    test('a no-stop dive bails out the same at either GF', () {
      final plain = solver.solve(_plan(depth: 18, minutes: 5))!;
      final own = solver.solve(
        _plan(depth: 18, minutes: 5, bailoutGfLow: 100, bailoutGfHigh: 100),
      )!;
      expect(own.worstCase.ttsSeconds, plain.worstCase.ttsSeconds);
    });

    test(
      'a repetitive dive is anchored at the bailout GF, not the plan GF',
      () {
        // Tissues still loaded from a dive before: the seed's anchor is a depth
        // taken at the plan's GF low.
        final loaded = BuhlmannGf(gfLow: 0.3, gfHigh: 0.7);
        final after = loaded.applySegment(
          loaded.initial(),
          const DecoSegment(
            startDepth: 50,
            endDepth: 50,
            durationSeconds: 2400,
          ),
          const OpenCircuit(fO2: 0.21),
        );
        TissueState seed(double low, double high) => seededTissueState(
          compartments: (after as BuhlmannState).compartments,
          surfaceInterval: const Duration(minutes: 10),
          gfLow: low,
          gfHigh: high,
        )!;
        final planSeed = seed(0.3, 0.7) as BuhlmannState;
        final bailoutSeed = seed(1, 1) as BuhlmannState;
        expect(
          planSeed.gfLowCeilingAnchor,
          greaterThan(bailoutSeed.gfLowCeilingAnchor),
        );
        expect(
          reanchoredSeed(
            planSeed,
            gfLow: 1,
            gfHigh: 1,
            environment: DiveEnvironment.standard,
          ).gfLowCeilingAnchor,
          bailoutSeed.gfLowCeilingAnchor,
        );

        final own = solver.solve(
          _plan(gfLow: 30, gfHigh: 70, bailoutGfLow: 100, bailoutGfHigh: 100),
          startState: planSeed,
        )!;
        final whole = solver.solve(
          _plan(gfLow: 100, gfHigh: 100),
          startState: bailoutSeed,
        )!;
        expect(own.worstCase.ttsSeconds, whole.worstCase.ttsSeconds);
        expect(own.ceilingTrace, whole.ceilingTrace);
      },
    );
  });

  group('a plan keeps its bailout GF', () {
    final plan = _plan(bailoutGfLow: 90, bailoutGfHigh: 95);

    test('through the editing state and back to Default', () {
      final state = stateFromDivePlan(plan);
      expect((state.bailoutGfLow, state.bailoutGfHigh), (90, 95));
      final back = divePlanFromState(state);
      expect((back.bailoutGfLow, back.bailoutGfHigh), (90, 95));

      final cleared = divePlanFromState(
        state.copyWith(clearBailoutGfLow: true, clearBailoutGfHigh: true),
        existing: plan,
      );
      expect((cleared.bailoutGfLow, cleared.bailoutGfHigh), (null, null));
    });

    test('through a plan file, an unusable value following Settings', () {
      final json = planToSubplanJson(plan);
      final read = subplanFromJson(json);
      expect((read.bailoutGfLow, read.bailoutGfHigh), (90, 95));

      expect(planToSubplanJson(_plan()), isNot(contains('bailoutGf')));

      final file = jsonDecode(json) as Map<String, dynamic>;
      (file['plan'] as Map<String, dynamic>)
        ..['bailoutGfLow'] = 'high'
        ..['bailoutGfHigh'] = 400;
      final odd = subplanFromJson(jsonEncode(file));
      expect((odd.bailoutGfLow, odd.bailoutGfHigh), (null, null));
    });

    test('and shares it with the series as a Decompression setting', () {
      final from = stateFromDivePlan(plan);
      final to = stateFromDivePlan(_plan());
      expect(changedGroups(to, from), {PlanSettingGroup.deco});
      final applied = applyGroup(PlanSettingGroup.deco, from: from, to: to);
      expect((applied.bailoutGfLow, applied.bailoutGfHigh), (90, 95));
      final reset = applyGroup(PlanSettingGroup.deco, from: to, to: applied);
      expect((reset.bailoutGfLow, reset.bailoutGfHigh), (null, null));
    });
  });

  test('the suggested bottom time allows for the bailout at its own GF', () {
    MaxSegmentDuration longest(domain.DivePlan plan) =>
        const MaxSegmentDurationSolver().solve(plan, segmentId: 'bottom');
    final same = longest(_plan());
    final own = longest(_plan(bailoutGfLow: 100, bailoutGfHigh: 100));

    // The bailout's reserve is what ends both, so its schedule decides.
    expect(same.limit?.limit, SegmentGasLimit.bailoutReserve);
    expect(own.limit?.limit, SegmentGasLimit.bailoutReserve);
    expect(own.maxMinutes, greaterThan(same.maxMinutes!));
  });
}
