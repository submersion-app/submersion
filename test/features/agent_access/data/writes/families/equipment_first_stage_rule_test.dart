import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/equipment_writes.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_component_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';

import '../../../../../helpers/first_stage_fixtures.dart';
import '../../../../../helpers/test_database.dart';

/// An agent writes a regulator set's connection, ports and ratings on its
/// first stage, not on the set, where nothing would read them (issue
/// #5807).
void main() {
  late EquipmentWrites writes;

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    writes = EquipmentWrites(RecordRepositories());
    await storeAssembly(
      gearWith('set', EquipmentType.regulator, attrs: {'lp_ports': 5}),
      [
        gearWith('xtx', EquipmentType.secondStage),
        gearWith('dst', EquipmentType.firstStage, name: 'DST left'),
      ],
    );
    await EquipmentRepository().createEquipment(
      gearWith('single', EquipmentType.regulator),
    );
  });
  tearDown(tearDownTestDatabase);

  Future<PlanBlock?> refuse(
    String id,
    List<Map<String, Object?>> attributes, {
    EquipmentType type = EquipmentType.regulator,
    Map<String, Object?> also = const {},
    SetSoFar soFar = const SetSoFar(),
  }) => writes.refuse(
    WriteCheck(
      kind: ChangeKind.update,
      id: id,
      values: {'attributes': jsonEncode(attributes), ...also},
      document: {'type': type.name, 'status': 'active'},
      soFar: soFar,
    ),
  );
  const three = [
    {'key': 'lp_ports', 'value_num': 3},
  ];

  test('a changed value on a set is refused, naming the first stage', () async {
    final block = await refuse('set', three);

    expect(block?.reason, BlockReason.invalidValue);
    expect(
      block?.detail,
      'attributes: lp_ports belongs to this regulator\'s first stage; write '
      'it on DST left (dst).',
    );
  });

  test('a new value on a set is refused', () async {
    final block = await refuse('set', const [
      {'key': 'lp_ports', 'value_num': 5},
      {'key': 'cold_water_rated', 'value_num': 1},
    ]);

    expect(block?.detail, contains('cold_water_rated'));
  });

  test('the value the set stores may be repeated or left out', () async {
    expect(
      await refuse('set', const [
        {'key': 'lp_ports', 'value_num': 5},
        {'key': 'dry_weight_kg', 'value_num': 1.2},
      ]),
      isNull,
    );
    expect(await refuse('set', const []), isNull);
  });

  test('a custom field of the same name is the agent\'s own', () async {
    expect(
      await refuse('set', const [
        {'key': 'lp_ports', 'is_custom': true, 'value_text': 'three'},
      ]),
      isNull,
    );
  });

  test('a regulator with no first stage, and the stage, are written', () async {
    expect(await refuse('single', three), isNull);
    expect(await refuse('dst', three, type: EquipmentType.firstStage), isNull);
  });

  test('an item turned into a regulator with a first stage counts', () async {
    await EquipmentRepository().createEquipment(
      gearWith('odd', EquipmentType.other),
    );
    await EquipmentComponentRepository().addComponent(
      parentId: 'odd',
      componentId: 'dst',
    );

    expect(
      await refuse(
        'odd',
        three,
        type: EquipmentType.other,
        also: {'type': 'regulator'},
      ),
      isNotNull,
    );
  });

  group('the changes earlier in the set count', () {
    test('a first stage taken off', () async {
      final part = (await EquipmentComponentRepository().getComponents(
        'set',
      )).last;

      expect(
        await refuse(
          'set',
          three,
          soFar: SetSoFar(
            deleted: {
              'equipment_components': {part.id},
            },
          ),
        ),
        isNull,
      );
    });

    test('a first stage deleted', () async {
      expect(
        await refuse(
          'set',
          three,
          soFar: const SetSoFar(
            deleted: {
              'equipment': {'dst'},
            },
          ),
        ),
        isNull,
      );
    });

    test('a first stage added', () async {
      expect(
        await refuse(
          'single',
          three,
          soFar: const SetSoFar(
            created: {
              'equipment_components': [
                {
                  'parent_equipment_id': 'single',
                  'component_equipment_id': 'dst',
                },
              ],
            },
          ),
        ),
        isNotNull,
      );
    });

    test('a first stage swapped for another item', () async {
      final part = (await EquipmentComponentRepository().getComponents(
        'set',
      )).last;

      expect(
        await refuse(
          'set',
          three,
          soFar: SetSoFar(
            values: {
              ('equipment_components', part.id): {
                'component_equipment_id': 'xtx',
              },
            },
          ),
        ),
        isNull,
      );
    });
  });
}
