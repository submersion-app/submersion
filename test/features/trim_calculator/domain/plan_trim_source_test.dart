import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/buoyancy/weight_prediction_engine.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_scene_builder.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/trim_calculator/domain/plan_trim_source.dart';
import 'package:submersion/features/weight_planner/data/services/plan_rig_buoyancy.dart';
import 'package:submersion/features/weight_planner/domain/plan_rig.dart';
import 'package:submersion/features/weight_presets/domain/entities/weight_preset.dart';

/// From your gear: the shared planning rig as a dive the trim scene builder
/// reads, and the lead it starts with (issue #5028).
void main() {
  final now = DateTime.utc(2026);
  TankPresetEntity al80(String id) => TankPresetEntity(
    id: id,
    name: 'al80',
    displayName: 'AL80',
    volumeLiters: 11.1,
    workingPressureBar: 207,
    material: TankMaterial.aluminum,
    createdAt: now,
    updatedAt: now,
  );
  const PlanRigBody none = (
    weightKg: null,
    heightCm: null,
    bodyFatPercent: null,
  );
  final model = WeightPredictionEngine.fit(
    observations: const [],
    gearById: (_) => null,
    bodyWeightKg: 80,
  );
  WeightEntryDraft entry(
    String label,
    double kg,
    WeightType type, {
    WeightSide? side,
  }) => (weightType: type, amountKg: kg, notes: '', label: label, side: side);
  WeightPreset preset(String id, List<(double, WeightType)> weights) =>
      WeightPreset(
        id: id,
        displayName: id,
        createdAt: now,
        updatedAt: now,
        entries: [
          for (final (i, (kg, type)) in weights.indexed)
            WeightPresetEntry(
              id: '$id-$i',
              presetId: id,
              weightType: type,
              amountKg: kg,
            ),
        ],
      );
  EquipmentSet set(
    String id, {
    List<String> presets = const [],
    List<String> includes = const [],
  }) => EquipmentSet(
    id: id,
    name: id,
    weightPresetIds: presets,
    includedSetIds: includes,
    createdAt: now,
    updatedAt: now,
  );

  test("the planned dive's cylinders match the model's tanks", () {
    final rig = PlanRig(tanks: [al80('a'), al80('b')]);
    final dive = planTrimDive(rig);
    final outcome = planRigOutcome(model, rig, none, leadKg: 6)!;
    final scene = TrimSceneBase(dive: dive, outcome: outcome).at(null);
    expect(
      scene.elements.where((e) => e.kind == TrimElementKind.tank),
      hasLength(2),
    );
    expect(dive.weights, isEmpty);
  });

  test('the planned dive carries the rig gear', () {
    const wing = EquipmentItem(id: 'w', name: 'Wing', type: EquipmentType.bcd);
    final dive = planTrimDive(
      const PlanRig(
        gear: [wing],
        provenance: [GearProvenance(equipmentId: 'w')],
      ),
    );
    expect(dive.equipment.map((i) => i.id), ['w']);
  });

  test('presets seed one row each, on their side', () {
    final rows = seedPlanLeadRows(
      presetEntries: [
        entry('a', 3, WeightType.integrated, side: WeightSide.left),
        entry('b', 2, WeightType.trimWeights),
      ],
      suggestedKg: 9,
      builtInKg: 0,
      stepKg: 0.5,
    );
    expect(rows.map((r) => r.kg), [3, 2]);
    expect(rows.first.spot, TrimSpot.hipPockets);
    expect(rows.first.lateral, TrimLateral.left);
    expect(rows.last.spot, TrimSpot.trimPockets);
  });

  test('no preset seeds the suggestion less built-in ballast, split in the '
      'hip pockets', () {
    final rows = seedPlanLeadRows(
      presetEntries: const [],
      suggestedKg: 7,
      builtInKg: 1,
      stepKg: 0.5,
    );
    expect(rows.single.kg, 6);
    expect(rows.single.spot, TrimSpot.hipPockets);
    expect(rows.single.lateral, TrimLateral.centre);
  });

  test('a suggestion smaller than the ballast seeds 0', () {
    final rows = seedPlanLeadRows(
      presetEntries: const [],
      suggestedKg: 1,
      builtInKg: 2,
      stepKg: 0.5,
    );
    expect(rows.single.kg, 0);
  });

  test('rounded to whole pounds for an imperial diver', () {
    const lb = 0.45359237;
    final rows = seedPlanLeadRows(
      presetEntries: const [],
      suggestedKg: 5.3,
      builtInKg: 0,
      stepKg: lb,
    );
    final pounds = rows.single.kg / lb;
    expect(pounds, closeTo(pounds.roundToDouble(), 1e-9));
  });

  test("the rig's sets, each once, in the order they were added", () {
    const rig = PlanRig(
      provenance: [
        GearProvenance(equipmentId: 'w', viaSetId: 'reef'),
        GearProvenance(equipmentId: 'l'),
        GearProvenance(equipmentId: 'c', viaSetId: 'camera'),
        GearProvenance(equipmentId: 'f', viaSetId: 'reef'),
      ],
    );
    expect(planRigSetIds(rig), ['reef', 'camera']);
  });

  test('every set brings its weights, as applying it to a dive would', () {
    final presets = {
      'pockets': preset('pockets', [(4, WeightType.integrated)]),
      'trim': preset('trim', [(1, WeightType.trimWeights)]),
      'camera': preset('camera', [(0.5, WeightType.belt)]),
    };
    final sets = {
      'base': set('base', presets: ['trim']),
      // An included set's weights come first, then the set's own.
      'reef': set('reef', presets: ['pockets'], includes: ['base']),
      'camera': set('camera', presets: ['camera']),
    };
    final weights = planSetWeights(
      ['reef', 'camera', 'gone'],
      setsById: sets,
      presetsById: presets,
    );
    expect(weights.map((w) => w.amountKg), [1, 4, 0.5]);
  });

  test('a preset reached twice seeds two rows, each its own', () {
    final rows = seedPlanLeadRows(
      presetEntries: [
        entry('', 2, WeightType.integrated),
        entry('', 2, WeightType.integrated),
      ],
      suggestedKg: 4,
      builtInKg: 0,
      stepKg: 0.5,
    );
    expect(rows, hasLength(2));
    expect(rows.map((r) => r.id).toSet(), hasLength(2));
  });
}
