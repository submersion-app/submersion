import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_spec_move.dart';

import '../../../../helpers/first_stage_fixtures.dart';

/// What a regulator set's own values do to the first stage they move to
/// (issue #5807).
void main() {
  EquipmentItem set(Map<String, Object> attrs) =>
      gearWith('set', EquipmentType.regulator, attrs: attrs);
  EquipmentItem stage(Map<String, Object> attrs) =>
      gearWith('dst', EquipmentType.firstStage, attrs: attrs);

  group('conflicts', () {
    test('are the fields both hold with different values, in field order', () {
      expect(
        firstStageSpecConflicts(
          set({'lp_ports': 5, 'connection': 'din', 'hp_ports': 2}),
          stage({'lp_ports': 4, 'connection': 'yoke', 'hp_ports': 2}),
        ),
        ['connection', 'lp_ports'],
      );
    });

    test('count a stated No against a Yes', () {
      expect(
        firstStageSpecConflicts(
          set({'cold_water_rated': 0}),
          stage({'cold_water_rated': 1}),
        ),
        ['cold_water_rated'],
      );
    });

    test('are none where either side is blank', () {
      expect(
        firstStageSpecConflicts(set({'lp_ports': 5}), stage({'hp_ports': 2})),
        isEmpty,
      );
    });
  });

  group('the stage after the move', () {
    test('has every value the set held, as its own', () {
      final moved = stageAfterMove(
        set({'connection': 'din', 'din_thread': 'm26x2', 'lp_ports': 5}),
        stage({}),
      );
      expect(curatedValues(moved), {
        'connection': 'din',
        'din_thread': 'm26x2',
        'lp_ports': 5,
      });
      expect(moved.attr('lp_ports')!.id, 'attr_dst_lp_ports');
      expect(moved.attributes.every((a) => a.equipmentId == 'dst'), isTrue);
    });

    test('keeps its own value unless the set\'s is taken', () {
      final from = set({'lp_ports': 5, 'hp_ports': 2, 'dry_weight_kg': 1.2});
      final onto = stage({'lp_ports': 4, 'dry_weight_kg': 0.7});
      expect(curatedValues(stageAfterMove(from, onto)), {
        'lp_ports': 4,
        'dry_weight_kg': 0.7,
        'hp_ports': 2,
      });
      expect(
        curatedValues(
          stageAfterMove(from, onto, takeFromSet: {'lp_ports'}),
        )['lp_ports'],
        5,
      );
    });

    test('has no DIN thread when it keeps its yoke connection', () {
      final from = set({'connection': 'din', 'din_thread': 'm26x2'});
      final onto = stage({'connection': 'yoke'});
      expect(curatedValues(stageAfterMove(from, onto)), {'connection': 'yoke'});
      expect(
        curatedValues(stageAfterMove(from, onto, takeFromSet: {'connection'})),
        {'connection': 'din', 'din_thread': 'm26x2'},
      );
    });
  });
}
