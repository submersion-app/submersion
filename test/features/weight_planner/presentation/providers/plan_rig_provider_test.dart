import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/weight_planner/presentation/providers/plan_rig_provider.dart';

import '../../../../helpers/mock_providers.dart';

/// The rig the Weight Calculator and the Trim Calculator share (issue #5028).
void main() {
  final now = DateTime.utc(2026);
  final al80 = TankPresetEntity(
    id: 'al80',
    name: 'al80',
    displayName: 'AL80',
    volumeLiters: 11.1,
    workingPressureBar: 207,
    material: TankMaterial.aluminum,
    createdAt: now,
    updatedAt: now,
  );
  const wing = EquipmentItem(id: 'w', name: 'Wing', type: EquipmentType.bcd);
  const light = EquipmentItem(
    id: 'l',
    name: 'Light',
    type: EquipmentType.light,
  );

  late ProviderContainer container;
  setUp(() {
    container = ProviderContainer(
      overrides: [
        currentDiverIdProvider.overrideWith(
          (ref) => MockCurrentDiverIdNotifier(),
        ),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      ],
    );
    addTearDown(container.dispose);
  });
  PlanRig rig() => container.read(planRigNotifierProvider);
  PlanRigNotifier notifier() =>
      container.read(planRigNotifierProvider.notifier);

  test('starts empty, in salt water, 18 m for 45 minutes', () {
    expect(rig().gear, isEmpty);
    expect(rig().tanks, isEmpty);
    expect(rig().water, WaterType.salt);
    expect(rig().maxDepthM, 18);
    expect(rig().bottomMinutes, 45);
  });

  test('gear and cylinders are added, changed and removed', () {
    notifier()
      ..setGear(
        const [wing, light],
        const [
          GearProvenance(equipmentId: 'w'),
          GearProvenance(equipmentId: 'l'),
        ],
      )
      ..addTank(al80)
      ..setWater(WaterType.fresh);
    expect(rig().gear.map((g) => g.id), ['w', 'l']);
    expect(rig().tanks, [al80]);
    expect(rig().water, WaterType.fresh);
    notifier()
      ..removeGear(light)
      ..removeTank(0);
    expect(rig().gear.map((g) => g.id), ['w']);
    expect(rig().provenance.map((p) => p.equipmentId), ['w']);
    expect(rig().tanks, isEmpty);
  });

  test('depth, bottom time and body text are kept', () {
    notifier()
      ..setMaxDepth(30)
      ..setBottomMinutes(20)
      ..setBodyText(weight: '82', bodyFat: '21');
    expect(rig().maxDepthM, 30);
    expect(rig().bottomMinutes, 20);
    expect(rig().bodyWeightText, '82');
    expect(rig().bodyFatText, '21');
    expect(rig().heightCmText, '');
  });

  test('seeding is marked once and stays marked', () {
    notifier().markSeeded(tanks: true);
    expect(rig().tanksSeeded, isTrue);
    expect(rig().bodyWeightSeeded, isFalse);
  });

  test(
    'another diver starts a fresh rig, their profile offered again',
    () async {
      notifier()
        ..setGear(const [wing], const [GearProvenance(equipmentId: 'w')])
        ..setBodyText(weight: '80')
        ..markSeeded(bodyWeight: true, tanks: true);
      await container
          .read(currentDiverIdProvider.notifier)
          .setCurrentDiver('diver-b');
      expect(rig().gear, isEmpty);
      expect(rig().bodyWeightText, isEmpty);
      expect(rig().bodyWeightSeeded, isFalse);
      expect(rig().tanksSeeded, isFalse);
    },
  );

  test(
    'a unit change clears the body fields and offers the profile again',
    () async {
      notifier()
        ..setGear(const [wing], const [GearProvenance(equipmentId: 'w')])
        ..setBodyText(weight: '80', heightCm: '180', bodyFat: '20')
        ..markSeeded(bodyWeight: true, height: true, bodyFat: true);
      await container
          .read(settingsProvider.notifier)
          .setWeightUnit(WeightUnit.pounds);
      expect(rig().bodyWeightText, isEmpty);
      expect(rig().bodyWeightSeeded, isFalse);
      // Body fat is a percentage in any unit; the gear stays.
      expect(rig().bodyFatText, '20');
      expect(rig().gear.map((g) => g.id), ['w']);
      await container
          .read(settingsProvider.notifier)
          .setDepthUnit(DepthUnit.feet);
      expect(rig().heightCmText, isEmpty);
      expect(rig().heightSeeded, isFalse);
    },
  );
}
