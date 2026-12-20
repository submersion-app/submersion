import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

import '../../../../helpers/test_database.dart';

/// A DIN thread is stored only beside a DIN connection (issue #5808),
/// whichever path saves the item.
void main() {
  late EquipmentRepository repository;
  late String firstStageId;

  setUp(() async {
    await setUpTestDatabase();
    repository = EquipmentRepository();
    firstStageId = (await repository.createEquipment(
      const EquipmentItem(id: '', name: 'DST', type: EquipmentType.firstStage),
    )).id;
  });

  tearDown(tearDownTestDatabase);

  EquipmentAttribute attr(String key, {String? text, double? num}) =>
      EquipmentAttribute.curated(
        equipmentId: firstStageId,
        key: key,
        valueText: text,
        valueNum: num,
      );

  Future<Map<String, EquipmentAttribute>> stored(String id) async => {
    for (final a in await repository.getAttributesForEquipment(id)) a.key: a,
  };

  test('a thread created under Yoke is not written', () async {
    final id = (await repository.createEquipment(
      const EquipmentItem(
        id: '',
        name: 'Yoke reg',
        type: EquipmentType.regulator,
        attributes: [
          EquipmentAttribute(
            id: '',
            equipmentId: '',
            key: 'connection',
            valueText: 'yoke',
          ),
          EquipmentAttribute(
            id: '',
            equipmentId: '',
            key: 'din_thread',
            valueText: 'm26x2',
          ),
        ],
      ),
    )).id;

    final saved = await stored(id);
    expect(saved['connection']?.valueText, 'yoke');
    expect(saved.containsKey('din_thread'), isFalse);
  });

  test('changing connection to yoke removes a stored thread', () async {
    await repository.saveAttributes(firstStageId, [
      attr('connection', text: 'din'),
      attr('din_thread', text: 'm26x2'),
      attr('lp_ports', num: 4),
    ]);
    expect((await stored(firstStageId))['din_thread']?.valueText, 'm26x2');

    await repository.saveAttributes(firstStageId, [
      attr('connection', text: 'yoke'),
      attr('din_thread', text: 'm26x2'),
      attr('lp_ports', num: 4),
    ]);

    final saved = await stored(firstStageId);
    expect(saved.containsKey('din_thread'), isFalse);
    expect(saved['connection']?.valueText, 'yoke');
    expect(saved['lp_ports']?.valueNum, 4);
  });

  test('a thread without connection is not written', () async {
    await repository.saveAttributes(firstStageId, [
      attr('din_thread', text: 'g58_300'),
    ]);

    expect(await stored(firstStageId), isEmpty);
  });

  test('a thread under DIN is kept', () async {
    await repository.saveAttributes(firstStageId, [
      attr('connection', text: 'din'),
      attr('din_thread', text: 'g58_200'),
    ]);

    expect((await stored(firstStageId))['din_thread']?.valueText, 'g58_200');
  });
}
