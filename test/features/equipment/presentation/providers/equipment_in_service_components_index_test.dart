import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';

void main() {
  final t0 = DateTime(2026, 1, 1);
  var seq = 0;
  EquipmentComponent edge(String parent, String child) => EquipmentComponent(
    id: 'c${seq++}',
    parentEquipmentId: parent,
    componentEquipmentId: child,
    createdAt: t0,
    updatedAt: t0,
  );
  EquipmentItem tank(String id, {EquipmentStatus? status}) => EquipmentItem(
    id: id,
    name: id,
    type: EquipmentType.tank,
    status: status ?? EquipmentStatus.active,
  );

  ProviderContainer containerWith({
    required List<EquipmentComponent> edges,
    required Future<List<EquipmentItem>> gear,
  }) {
    final container = ProviderContainer(
      overrides: [
        equipmentComponentsIndexProvider.overrideWith(
          (ref) async => ComponentsIndex.fromRows(edges),
        ),
        allEquipmentProvider.overrideWith((ref) => gear),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<ComponentsIndex> settled(ProviderContainer container) async {
    container.listen(equipmentInServiceComponentsIndexProvider, (_, _) {});
    await container.read(equipmentComponentsIndexProvider.future);
    return container.read(equipmentInServiceComponentsIndexProvider).value!;
  }

  group('equipmentInServiceComponentsIndexProvider (#5745)', () {
    test('a retired twin set lets go of the tanks in service', () async {
      final container = containerWith(
        edges: [edge('twin', 'left'), edge('twin', 'right')],
        gear: Future.value([
          tank('twin', status: EquipmentStatus.retired),
          tank('left'),
          tank('right'),
        ]),
      );
      await container.read(allEquipmentProvider.future);

      final index = await settled(container);

      expect(index.componentCount('twin'), 0);
      expect(index.parentIdsOf('left'), isEmpty);
    });

    test('a sold or wishlist assembly is told apart', () async {
      final container = containerWith(
        edges: [edge('sold-twin', 'left'), edge('wanted-twin', 'right')],
        gear: Future.value([
          tank('sold-twin', status: EquipmentStatus.sold),
          tank('wanted-twin', status: EquipmentStatus.wanted),
          tank('left'),
          tank('right'),
        ]),
      );
      await container.read(allEquipmentProvider.future);

      final index = await settled(container);

      expect(index.parentIdsOf('left'), isEmpty);
      expect(index.parentIdsOf('right'), ['wanted-twin']);
    });

    test('an assembly not owned has not left the kit (#3326)', () async {
      final container = containerWith(
        edges: [edge('rented-twin', 'left')],
        gear: Future.value([
          tank(
            'rented-twin',
            status: EquipmentStatus.rental,
          ).copyWith(isActive: false),
          tank('left'),
        ]),
      );
      await container.read(allEquipmentProvider.future);

      final index = await settled(container);

      expect(index.parentIdsOf('left'), ['rented-twin']);
    });

    test('a lost assembly still marked active lets go too', () async {
      // Lost gear is gone whether or not its row was made inactive, as the
      // Lost badge says (departedStatusOf).
      final container = containerWith(
        edges: [edge('lost-twin', 'left'), edge('old-twin', 'lost-tank')],
        gear: Future.value([
          tank('lost-twin', status: EquipmentStatus.lost),
          tank('left'),
          tank('old-twin', status: EquipmentStatus.retired),
          tank('lost-tank', status: EquipmentStatus.lost),
        ]),
      );
      await container.read(allEquipmentProvider.future);

      final index = await settled(container);

      expect(index.parentIdsOf('left'), isEmpty);
      // A lost tank is not in service, so its retired set keeps it.
      expect(index.parentIdsOf('lost-tank'), ['old-twin']);
    });

    test('an assembly not among the gear keeps its parts', () async {
      final container = containerWith(
        edges: [edge('their-twin', 'left')],
        gear: Future.value([tank('left')]),
      );
      await container.read(allEquipmentProvider.future);

      final index = await settled(container);

      expect(index.parentIdsOf('left'), ['their-twin']);
    });

    test('is the stored index until the gear loads', () async {
      final gear = Completer<List<EquipmentItem>>();
      final container = containerWith(
        edges: [edge('twin', 'left')],
        gear: gear.future,
      );

      final index = await settled(container);

      expect(index.parentIdsOf('left'), ['twin']);
      gear.complete([
        tank('twin', status: EquipmentStatus.retired),
        tank('left'),
      ]);
      await container.read(allEquipmentProvider.future);
      expect(
        container
            .read(equipmentInServiceComponentsIndexProvider)
            .value!
            .parentIdsOf('left'),
        isEmpty,
      );
    });
  });
}
