import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/services/components_index.dart';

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

  group('withoutRetiredHolds (#5745)', () {
    test('a retired twin set no longer holds the tanks still in use', () {
      final index = ComponentsIndex.fromRows([
        edge('twin', 'left'),
        edge('twin', 'right'),
      ]);

      final held = index.withoutRetiredHolds({'left', 'right'});

      expect(held.componentCount('twin'), 0);
      expect(held.isAssembly('twin'), isFalse);
      expect(held.parentIdsOf('left'), isEmpty);
      expect(held.parentIdsOf('right'), isEmpty);
    });

    test('a retired assembly keeps the parts retired with it', () {
      final index = ComponentsIndex.fromRows([
        edge('twin', 'left'),
        edge('twin', 'right'),
      ]);

      // Only the right tank went back into service.
      final held = index.withoutRetiredHolds({'right'});

      expect(held.byParent['twin']!.map((e) => e.componentEquipmentId), [
        'left',
      ]);
      expect(held.parentIdsOf('left'), ['twin']);
      expect(held.parentIdsOf('right'), isEmpty);
    });

    test('an assembly in service keeps every part, in its order', () {
      final index = ComponentsIndex.fromRows([
        edge('reg', 'first'),
        edge('reg', 'second'),
        edge('old-reg', 'second'),
      ]);

      final held = index.withoutRetiredHolds({'reg', 'first', 'second'});

      expect(held.byParent['reg']!.map((e) => e.componentEquipmentId), [
        'first',
        'second',
      ]);
      // The rebuilt regulator set still names the old one's second stage
      // only through the set in service.
      expect(held.parentIdsOf('second'), ['reg']);
      expect(held.componentCount('old-reg'), 0);
    });

    test('a retired part of an assembly in service stays its part', () {
      final index = ComponentsIndex.fromRows([edge('reg', 'old-hose')]);

      final held = index.withoutRetiredHolds({'reg'});

      expect(held.parentIdsOf('old-hose'), ['reg']);
    });

    test('is the same index when nothing is dropped', () {
      final index = ComponentsIndex.fromRows([edge('reg', 'first')]);

      expect(
        identical(index.withoutRetiredHolds({'reg', 'first'}), index),
        isTrue,
      );
      expect(identical(index.withoutRetiredHolds(const {}), index), isTrue);
    });
  });
}
