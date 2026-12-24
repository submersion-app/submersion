import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';

import '../../../../helpers/first_stage_fixtures.dart';

/// Which values of a regulator set belong to its first stage (issue #5807).
void main() {
  final set = gearWith('set', EquipmentType.regulator);
  final dst = gearWith('dst', EquipmentType.firstStage);
  final mk25 = gearWith('mk25', EquipmentType.firstStage);
  final second = gearWith('xtx', EquipmentType.secondStage);

  test('every key is on a regulator and on a first stage', () {
    for (final type in [EquipmentType.regulator, EquipmentType.firstStage]) {
      expect(
        EquipmentAttributeCatalog.attributesFor(type).map((d) => d.key),
        containsAll(kFirstStageSpecKeys),
      );
    }
  });

  group('firstStagesOf', () {
    test('is empty for a regulator with no parts', () {
      expect(firstStagesOf(set, const []), isEmpty);
    });

    test('is the first stage part, not the second stage', () {
      expect(firstStagesOf(set, partsOf('set', [second, dst])), [dst]);
    });

    test('keeps the parts\' order', () {
      expect(firstStagesOf(set, partsOf('set', [mk25, second, dst])), [
        mk25,
        dst,
      ]);
    });

    test('counts a retired first stage', () {
      final retired = gearWith(
        'old',
        EquipmentType.firstStage,
        status: EquipmentStatus.retired,
      );
      expect(firstStagesOf(set, partsOf('set', [retired])), [retired]);
    });

    test('is empty for a BCD that holds a first stage', () {
      final bcd = gearWith('bcd', EquipmentType.bcd);
      expect(firstStagesOf(bcd, partsOf('bcd', [dst])), isEmpty);
    });

    test('skips a part whose item is not known', () {
      final unknown = EquipmentComponent(
        id: 'c',
        parentEquipmentId: 'set',
        componentEquipmentId: 'gone',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      expect(firstStagesOf(set, [unknown]), isEmpty);
    });
  });

  group('the set with its stage\'s values', () {
    const customPorts = EquipmentAttribute(
      id: 'custom',
      equipmentId: 'set',
      key: 'lp_ports',
      isCustom: true,
      valueText: 'five',
    );
    final holding = gearWith(
      'set',
      EquipmentType.regulator,
      brand: 'Apeks',
      attrs: {'lp_ports': 5, 'environmentally_sealed': 1, 'dry_weight_kg': 1.2},
    );
    final set = holding.copyWith(
      attributes: [...holding.attributes, customPorts],
    );
    final stage = gearWith(
      'dst',
      EquipmentType.firstStage,
      attrs: {'connection': 'din', 'lp_ports': 4, 'dry_weight_kg': 0.7},
    );

    test('takes the stage\'s first-stage values and drops its own', () {
      final shown = withFirstStageSpecsOf(set, stage);
      expect(curatedValues(shown), {
        'lp_ports': 4,
        'dry_weight_kg': 1.2,
        'connection': 'din',
      });
      expect(shown.brand, 'Apeks');
      expect(shown.attributes, contains(customPorts));
      expect(shown.attributes.every((a) => a.equipmentId == 'set'), isTrue);
    });

    test('splits back into both items as they were', () {
      final split = splitFirstStageSpecs(
        withFirstStageSpecsOf(set, stage),
        set: set,
        stage: stage,
      );
      expect(split.set.attributes, unorderedEquals(set.attributes));
      expect(split.stage, stage);
    });

    test('splits a change to the stage or to the set to its own item', () {
      final shown = withFirstStageSpecsOf(set, stage);
      final changed = shown.copyWith(
        brand: 'Apeks Marine',
        attributes: [
          for (final a in shown.attributes)
            if (a.isCustom || a.key != 'lp_ports') a,
          EquipmentAttribute.curated(
            equipmentId: 'set',
            key: 'hp_ports',
            valueNum: 2,
          ),
        ],
      );
      final split = splitFirstStageSpecs(changed, set: set, stage: stage);
      expect(split.set.brand, 'Apeks Marine');
      expect(curatedValues(split.set), curatedValues(set));
      expect(split.stage.brand, isNull);
      expect(curatedValues(split.stage), {
        'connection': 'din',
        'dry_weight_kg': 0.7,
        'hp_ports': 2,
      });
      expect(split.stage.attr('hp_ports')!.id, 'attr_dst_hp_ports');
    });

    test('lists and clears the set\'s own values only', () {
      expect(firstStageSpecsOf(set).map((a) => a.key), [
        'environmentally_sealed',
        'lp_ports',
      ]);
      final cleared = withoutFirstStageSpecs(set);
      expect(curatedValues(cleared), {'dry_weight_kg': 1.2});
      expect(cleared.attributes, contains(customPorts));
    });
  });
}
