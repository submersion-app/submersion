import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/buoyancy_twin.dart';
import 'package:submersion/core/buoyancy/twin_analyzer.dart';
import 'package:submersion/core/buoyancy/weight_prediction_engine.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/weight_planner/presentation/providers/plan_buoyancy_twin_provider.dart';
import 'package:submersion/features/weight_planner/presentation/providers/weight_planner_providers.dart';

import '../../../../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var nextId = 0;
  PlanSegment seg(double target, int dur) => PlanSegment(
    id: 'seg-${nextId++}',
    targetDepth: target,
    durationSeconds: dur,
    tankId: 't1',
    gasMix: const GasMix(o2: 21),
  );

  // Waypoints only: each leg starts where the previous one ended, so the
  // descent/bottom/ascent/stop shape is implied rather than declared.
  final plan = [
    seg(30, 60), // descend to 30 m
    seg(30, 1200), // bottom
    seg(5, 150), // ascend to 5 m
    seg(5, 180), // safety stop
    seg(0, 30), // surface
  ];

  test('synthesized profile has monotonic timestamps', () {
    final profile = synthesizePlanProfile(plan);
    for (var i = 1; i < profile.length; i++) {
      expect(profile[i].timestamp, greaterThan(profile[i - 1].timestamp));
    }
  });

  test('bottom segment produces interior samples every 30 s', () {
    final profile = synthesizePlanProfile(plan);
    final bottom = profile
        .where((s) => s.depthM == 30 && s.timestamp > 60 && s.timestamp < 1260)
        .toList();
    expect(bottom.length, greaterThan(30)); // ~38 interior points
    expect(bottom[1].timestamp - bottom[0].timestamp, 30);
  });

  test('empty plan yields an empty profile', () {
    expect(synthesizePlanProfile(const []), isEmpty);
  });

  test('skips zero-duration segments to keep timestamps monotonic', () {
    // The segment editor defaults a blank/invalid duration field to 0, so a
    // 0-minute leg is reachable. It must not emit a duplicate timestamp.
    final withZero = [
      seg(30, 60),
      seg(30, 0), // blank duration field
      seg(5, 150),
      seg(5, 180),
    ];
    final profile = synthesizePlanProfile(withZero);
    for (var i = 1; i < profile.length; i++) {
      expect(
        profile[i].timestamp,
        greaterThan(profile[i - 1].timestamp),
        reason: 'a zero-duration leg duplicated a timestamp at sample $i',
      );
    }
  });

  test('anchor detection finds the safety stop', () {
    final model = WeightPredictionEngine.fit(
      observations: const [],
      gearById: (_) => null,
      bodyWeightKg: 75,
    );
    final rig = _rigTerms(model);
    final input = TwinInput(
      profile: synthesizePlanProfile(plan),
      tanks: const [
        TwinTankInput(
          id: 't1',
          label: 'al80',
          presetName: 'al80',
          volumeL: 11,
          workingPressureBar: 207,
          material: TankMaterial.aluminum,
          o2Percent: 21,
          startPressureBar: 200,
          endPressureBar: 60,
        ),
      ],
      suit: rig.suit,
      staticTerms: rig.staticTerms,
      leadKg: 6,
      droppableLeadKg: 6,
      environment: DiveEnvironment.forConditions(),
      totalMassKg: rig.totalMassKg,
    );
    final outputs = TwinAnalyzer.analyze(runBuoyancyTwin(input));
    expect(outputs.verdict.anchor.kind, TwinAnchorKind.detectedStop);
    expect(outputs.verdict.anchor.depthM, closeTo(5.0, 0.5));
  });

  /// A plan with an al80 tank and [segments], [plan] unless given.
  /// settingsProvider reaches the database through DiverRepository, and the
  /// plan notifier is built from settings; the pure cases above do not need
  /// it, so only the cases below set up the database.
  Future<(ProviderContainer, DivePlanNotifier)> planContainer({
    List<EquipmentItem> equipment = const [],
    List<PlanSegment>? segments,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        allEquipmentProvider.overrideWith((ref) async => equipment),
        latestDiverWeightProvider.overrideWith((ref) async => null),
        weightCalibrationProvider.overrideWith(
          (ref) async => WeightPredictionEngine.fit(
            observations: const [],
            gearById: (_) => null,
            bodyWeightKg: 75,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    // Warm the async overrides the provider reads via valueOrNull.
    await container.read(allEquipmentProvider.future);
    await container.read(weightCalibrationProvider.future);
    await container.read(latestDiverWeightProvider.future);

    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.addTank(
      const DiveTank(
        id: 't1',
        volume: 11,
        workingPressure: 207,
        startPressure: 200,
        material: TankMaterial.aluminum,
        presetName: 'al80',
        gasMix: GasMix(o2: 21),
      ),
    );
    for (final s in segments ?? plan) {
      notifier.addSegment(s);
    }
    return (container, notifier);
  }

  test('planned lead is a total: gear ballast is not added on top', () async {
    // plannedWeightKg is only ever written as a snapshot of
    // prediction.totalKg, and since #1103 that prediction is trained on
    // observations whose carriedKg already includes ballast built into the
    // rig. Adding EquipmentLead here would double-count it, so the planned
    // figure must pass through untouched even when the rig carries 5 kg of
    // weights-type gear.
    const plate = EquipmentItem(
      id: 'plate',
      name: 'Weighted backplate',
      type: EquipmentType.weights,
      attributes: [
        EquipmentAttribute(
          id: 'a1',
          equipmentId: 'plate',
          key: EquipmentAttrKeys.dryWeightKg,
          valueNum: 5.0,
        ),
      ],
    );
    final (container, notifier) = await planContainer(equipment: const [plate]);
    notifier.setEquipmentIds(const ['plate']);
    notifier.setPlannedWeight(6.0, null);

    final outcome = container.read(planBuoyancyTwinProvider);
    expect(outcome, isNotNull);
    expect(outcome!.result.input.leadKg, closeTo(6.0, 1e-9));
  });

  test('a fresh-water plan feeds the twin a fresh-water predicted lead '
      '(issue #3090)', () async {
    final (container, notifier) = await planContainer();

    notifier.updateWaterType(WaterType.salt);
    final saltLead = container
        .read(planBuoyancyTwinProvider)!
        .result
        .input
        .leadKg;

    notifier.updateWaterType(WaterType.fresh);
    final outcome = container.read(planBuoyancyTwinProvider)!;
    final freshPrediction = container.read(planWeightPredictionProvider)!;
    // With no planned weight copied, the twin's lead is the live prediction,
    // and both now use the plan's fresh water.
    expect(outcome.result.input.leadKg, closeTo(freshPrediction.totalKg, 1e-9));
    expect(
      outcome.result.input.environment.waterDensityKgM3,
      DiveEnvironment.forConditions(
        waterType: WaterType.fresh,
      ).waterDensityKgM3,
    );
    expect(saltLead - outcome.result.input.leadKg, greaterThan(1.5));
  });

  group('end pressures come from the plan engine (issue #4010)', () {
    TwinTankInput twinTank(ProviderContainer container) => container
        .read(planBuoyancyTwinProvider)!
        .result
        .input
        .tanks
        .firstWhere((t) => t.id == 't1');

    double? engineRemaining(ProviderContainer container) => container
        .read(planOutcomeProvider)
        .tankUsages
        .firstWhere((u) => u.tankId == 't1')
        .remainingPressure;

    test('the computed ascent is breathed from the tank', () async {
      final (container, notifier) = await planContainer(
        segments: [seg(30, 120), seg(30, 1500)],
      );
      notifier.setPlannedWeight(6.0, null);
      expect(container.read(planOutcomeProvider).stops, isNotEmpty);

      final tank = twinTank(container);

      expect(tank.startPressureBar, 200);
      expect(tank.endPressureBar, closeTo(engineRemaining(container)!, 1e-9));
    });

    test(
      'the profile runs through the computed stops to the surface',
      () async {
        final (container, notifier) = await planContainer(
          segments: [seg(30, 120), seg(30, 1500)],
        );
        notifier.setPlannedWeight(6.0, null);
        final outcome = container.read(planOutcomeProvider);

        final twin = container.read(planBuoyancyTwinProvider)!;
        final profile = twin.result.input.profile;

        expect(outcome.stops, isNotEmpty);
        expect(profile.last.depthM, 0);
        expect(profile.last.timestamp, outcome.runtimeSeconds);
        for (var i = 1; i < profile.length; i++) {
          expect(profile[i].timestamp, greaterThan(profile[i - 1].timestamp));
        }
        expect(twin.outputs.verdict.anchor.kind, TwinAnchorKind.detectedStop);
        expect(
          twin.outputs.verdict.anchor.depthM,
          closeTo(outcome.stops.last.depthMeters, 0.5),
        );
      },
    );

    test('a quick plan is held at depth, not drawn as one slow descent '
        '(#5183)', () async {
      final (container, notifier) = await planContainer(
        segments: [
          const PlanSegment(
            id: 'quick',
            targetDepth: 30,
            durationSeconds: 1500,
            tankId: 't1',
            gasMix: GasMix(o2: 21),
            splitAtConfiguredRate: true,
          ),
        ],
      );
      notifier.setPlannedWeight(6.0, null);
      final outcome = container.read(planOutcomeProvider);

      final profile = container
          .read(planBuoyancyTwinProvider)!
          .result
          .input
          .profile;

      // Held at 30 m for most of the 25 min, sampled every 30 s.
      expect(profile.where((s) => s.depthM == 30).length, greaterThan(40));
      expect(profile.last.timestamp, outcome.runtimeSeconds);
    });

    test('a no-stop ascent is sampled on the way up', () async {
      final (container, notifier) = await planContainer(
        segments: [seg(18, 60), seg(18, 300)],
      );
      notifier.setPlannedWeight(6.0, null);
      expect(container.read(planOutcomeProvider).stops, isEmpty);

      final profile = container
          .read(planBuoyancyTwinProvider)!
          .result
          .input
          .profile;

      final inWater = profile.where(
        (s) => s.depthM > TwinAnalyzer.kSurfaceDepthM,
      );
      expect(inWater.last.depthM, lessThan(6));
    });

    test('a shortfall reads as an empty tank, not negative gas', () async {
      final (container, notifier) = await planContainer(
        segments: [seg(40, 120), seg(40, 7200)],
      );
      notifier.setPlannedWeight(6.0, null);
      expect(engineRemaining(container), lessThan(0));

      expect(twinTank(container).endPressureBar, 0);
    });

    test('an altitude of 0 is the same water the engine reads', () async {
      final (container, notifier) = await planContainer();
      notifier.setPlannedWeight(6.0, null);
      notifier.updateAltitude(0);

      expect(
        container.read(planBuoyancyTwinProvider)!.result.input.environment,
        PlanEngine.environmentFor(
          divePlanFromState(container.read(divePlanNotifierProvider)),
        ),
      );
    });

    test('a plan with no segments has no end pressure yet', () async {
      final (container, notifier) = await planContainer(segments: const []);
      notifier.setPlannedWeight(6.0, null);

      final tank = twinTank(container);

      expect(tank.startPressureBar, isNull);
      expect(tank.endPressureBar, isNull);
    });
  });
}

// Minimal rig terms with no suit so the test does not depend on gear.
({TwinSuitInput suit, List<TwinStaticTerm> staticTerms, double totalMassKg})
_rigTerms(FittedWeightModel model) => (
  suit: const TwinSuitInput(
    kind: TwinSuitKind.none,
    anchorKg: 0,
    source: TermSource.typeDefault,
  ),
  staticTerms: [
    TwinStaticTerm(
      label: 'personal',
      kg: model.personalCoefficient,
      source: TermSource.typeDefault,
    ),
  ],
  totalMassKg: 90,
);
