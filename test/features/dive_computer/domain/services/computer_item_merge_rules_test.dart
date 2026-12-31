import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/domain/services/computer_item_merge_rules.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

DiveComputer _computer(
  String id, {
  int diveCount = 0,
  bool isFavorite = false,
}) => DiveComputer(
  id: id,
  name: id,
  diveCount: diveCount,
  isFavorite: isFavorite,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

MergeCandidate _item(
  String itemId, [
  List<DiveComputer> computers = const [],
]) => (itemId: itemId, computers: computers);

void main() {
  group('planComputerItemMerge', () {
    test('keeps a registered item: its registration survives, the other '
        'folds', () {
      final plan = planComputerItemMerge(
        candidates: [
          _item('A', [_computer('c1')]),
          _item('B', [_computer('c2')]),
        ],
        keepItemId: 'A',
      );

      expect(plan.keepItemId, 'A');
      expect(plan.survivorComputerId, 'c1');
      expect(plan.duplicateComputerIds, ['c2']);
      expect(plan.foldItemIds, ['B']);
    });

    test('keeps a hand-added item: the default survivor of all registrations '
        'survives', () {
      final plan = planComputerItemMerge(
        candidates: [
          _item('A'),
          _item('B', [_computer('c2', diveCount: 3)]),
          _item('C', [_computer('c3', diveCount: 84)]),
        ],
        keepItemId: 'A',
      );

      expect(plan.survivorComputerId, 'c3');
      expect(plan.duplicateComputerIds, ['c2']);
      expect(plan.foldItemIds, ['B', 'C']);
    });

    test('two hand-added items fold with no registration', () {
      final plan = planComputerItemMerge(
        candidates: [_item('A'), _item('B')],
        keepItemId: 'B',
      );

      expect(plan.survivorComputerId, isNull);
      expect(plan.duplicateComputerIds, isEmpty);
      expect(plan.foldItemIds, ['A']);
    });

    test('one item with two registrations merges them and folds nothing', () {
      final plan = planComputerItemMerge(
        candidates: [
          _item('A', [_computer('c1', diveCount: 9), _computer('c2')]),
        ],
        keepItemId: 'A',
      );

      expect(plan.survivorComputerId, 'c1');
      expect(plan.duplicateComputerIds, ['c2']);
      expect(plan.foldItemIds, isEmpty);
    });

    test('kept item with two registrations picks the default survivor among '
        'its own', () {
      final plan = planComputerItemMerge(
        candidates: [
          _item('A', [_computer('c1'), _computer('c2', isFavorite: true)]),
          _item('B', [_computer('c3', diveCount: 500)]),
        ],
        keepItemId: 'A',
      );

      expect(plan.survivorComputerId, 'c2');
      expect(plan.duplicateComputerIds, ['c1', 'c3']);
      expect(plan.foldItemIds, ['B']);
    });

    test('a record with no item joins the merge as a duplicate', () {
      final plan = planComputerItemMerge(
        candidates: [
          _item('A', [_computer('c1', diveCount: 9)]),
        ],
        loose: [_computer('c2')],
        keepItemId: 'A',
      );

      expect(plan.survivorComputerId, 'c1');
      expect(plan.duplicateComputerIds, ['c2']);
      expect(plan.foldItemIds, isEmpty);
    });

    test('a record with no item survives into a kept hand-added item', () {
      final plan = planComputerItemMerge(
        candidates: [_item('H')],
        loose: [_computer('c2')],
        keepItemId: 'H',
      );

      expect(plan.survivorComputerId, 'c2');
      expect(plan.duplicateComputerIds, isEmpty);
      expect(plan.foldItemIds, isEmpty);
    });

    test('throws when keep is not a candidate', () {
      expect(
        () => planComputerItemMerge(
          candidates: [_item('A'), _item('B')],
          keepItemId: 'Z',
        ),
        throwsArgumentError,
      );
    });

    test('throws for one item with one registration', () {
      expect(
        () => planComputerItemMerge(
          candidates: [
            _item('A', [_computer('c1')]),
          ],
          keepItemId: 'A',
        ),
        throwsArgumentError,
      );
    });

    test('a repeated item counts once', () {
      expect(
        () => planComputerItemMerge(
          candidates: [_item('A'), _item('A')],
          keepItemId: 'A',
        ),
        throwsArgumentError,
      );
    });
  });

  group('defaultKeptItemId', () {
    test("the favourite registration's item wins", () {
      expect(
        defaultKeptItemId([
          _item('A', [_computer('c1', diveCount: 80)]),
          _item('B'),
          _item('C', [_computer('c3', isFavorite: true)]),
        ]),
        'C',
      );
    });

    test('all hand-added gives the first', () {
      expect(defaultKeptItemId([_item('A'), _item('B')]), 'A');
    });
  });

  group('computerItemQualifies', () {
    const computer = EquipmentItem(
      id: 'i',
      diverId: 'me',
      name: 'Perdix',
      type: EquipmentType.computer,
    );

    test('an owned computer item qualifies', () {
      expect(
        computerItemQualifies(
          item: computer,
          hasRegistration: false,
          activeDiverId: 'me',
        ),
        isTrue,
      );
    });

    test('a regulator does not', () {
      expect(
        computerItemQualifies(
          item: computer.copyWith(type: EquipmentType.regulator),
          hasRegistration: false,
          activeDiverId: 'me',
        ),
        isFalse,
      );
    });

    test("another diver's item does not", () {
      expect(
        computerItemQualifies(
          item: computer.copyWith(diverId: 'wife'),
          hasRegistration: true,
          activeDiverId: 'me',
        ),
        isFalse,
      );
    });

    test('an item outside the kit needs a registration behind it (#3326)', () {
      for (final registered in [false, true]) {
        expect(
          computerItemQualifies(
            item: computer.copyWith(
              status: EquipmentStatus.rental,
              isActive: false,
            ),
            hasRegistration: registered,
            activeDiverId: 'me',
          ),
          registered,
        );
      }
    });

    test('a Wanted item added by hand does not', () {
      expect(
        computerItemQualifies(
          item: computer.copyWith(status: EquipmentStatus.wanted),
          hasRegistration: false,
          activeDiverId: 'me',
        ),
        isFalse,
      );
    });

    test('a Wanted item with a registration does', () {
      expect(
        computerItemQualifies(
          item: computer.copyWith(status: EquipmentStatus.wanted),
          hasRegistration: true,
          activeDiverId: 'me',
        ),
        isTrue,
      );
    });

    test('no active diver qualifies any owner', () {
      expect(
        computerItemQualifies(
          item: computer.copyWith(diverId: 'wife'),
          hasRegistration: false,
          activeDiverId: null,
        ),
        isTrue,
      );
    });
  });
}
