import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/presentation/pages/device_list_page.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_item_merge_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/device_item_providers.dart';

import '../../../../helpers/computer_items_override.dart';
import '../../../../helpers/fake_computer_item_merger.dart';
import '../../../../helpers/test_app.dart';

DiveComputer _makeComputer({
  required String id,
  required String name,
  int diveCount = 0,
}) {
  return DiveComputer(
    id: id,
    name: name,
    serialNumber: '3101949313',
    diveCount: diveCount,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
}

void main() {
  late FakeComputerItemMerger merger;

  setUp(() {
    merger = FakeComputerItemMerger();
  });

  Future<void> pumpList(WidgetTester tester, List<DiveComputer> computers) {
    return tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          computerItemsFromComputers,
          allDiveComputersProvider.overrideWith((ref) async => computers),
          computerItemMergerProvider.overrideWithValue(merger),
        ],
        child: const DeviceListPage(),
      ),
    );
  }

  group('DeviceListPage merge action', () {
    testWidgets('is disabled until two computers are checked', (tester) async {
      await pumpList(tester, [
        _makeComputer(id: 'c1', name: 'Petrel 3'),
        _makeComputer(id: 'c2', name: 'ssss'),
      ]);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('enter_selection')));
      await tester.pumpAndSettle();

      final mergeButton = find.byKey(const ValueKey('selection_action_merge'));
      expect(mergeButton, findsOneWidget);
      expect(tester.widget<IconButton>(mergeButton).onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('selection_select_all')));
      await tester.pumpAndSettle();

      expect(tester.widget<IconButton>(mergeButton).onPressed, isNotNull);
    });

    testWidgets('opens the merge sheet for the checked computers and reports', (
      tester,
    ) async {
      await pumpList(tester, [
        _makeComputer(id: 'c1', name: 'Petrel 3', diveCount: 21),
        _makeComputer(id: 'c2', name: 'ssss', diveCount: 2),
      ]);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('enter_selection')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_select_all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_action_merge')));
      await tester.pumpAndSettle();

      expect(find.text('Merge Dive Computers'), findsOneWidget);
      expect(find.byKey(const ValueKey('merge_keep_gear-c1')), findsOneWidget);
      expect(find.byKey(const ValueKey('merge_keep_gear-c2')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('merge_confirm')));
      await tester.pumpAndSettle();

      expect(merger.keptItemId, 'gear-c1');
      expect(merger.itemIds, ['gear-c1', 'gear-c2']);
      expect(find.text('1 item merged into Petrel 3'), findsOneWidget);
      // Selection mode is left behind once the merge completes.
      expect(find.byKey(const ValueKey('enter_selection')), findsOneWidget);
    });

    testWidgets('merges every registration behind the checked items '
        '(review)', (tester) async {
      final a1 = _makeComputer(id: 'c1', name: 'Petrel 3', diveCount: 21);
      final a2 = _makeComputer(id: 'c2', name: 'Petrel 3 (old)');
      final b1 = _makeComputer(id: 'c3', name: 'ssss');
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            computerItemsProvider.overrideWith(
              (ref) async => [
                (
                  item: const EquipmentItem(
                    id: 'gear-a',
                    name: 'Petrel 3',
                    type: EquipmentType.computer,
                  ),
                  computers: [a1, a2],
                ),
                (
                  item: const EquipmentItem(
                    id: 'gear-b',
                    name: 'ssss',
                    type: EquipmentType.computer,
                  ),
                  computers: [b1],
                ),
              ],
            ),
            allDiveComputersProvider.overrideWith((ref) async => [a1, a2, b1]),
            computerItemMergerProvider.overrideWithValue(merger),
          ],
          child: const DeviceListPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('enter_selection')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_select_all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_action_merge')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('merge_confirm')));
      await tester.pumpAndSettle();

      expect(merger.itemIds, ['gear-a', 'gear-b']);
    });

    testWidgets('dismissing the sheet keeps the selection', (tester) async {
      await pumpList(tester, [
        _makeComputer(id: 'c1', name: 'Petrel 3'),
        _makeComputer(id: 'c2', name: 'ssss'),
      ]);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('enter_selection')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_select_all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_action_merge')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(merger.itemIds, isNull);
      expect(
        find.byKey(const ValueKey('selection_action_merge')),
        findsOneWidget,
      );
    });
    testWidgets('a hand-added item merges with a downloaded one (#5840)', (
      tester,
    ) async {
      // This selection used to cancel silently: one registration only.
      final perdix = _makeComputer(
        id: 'c1',
        name: 'Perdix 2 Ti',
        diveCount: 84,
      );
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            computerItemsProvider.overrideWith(
              (ref) async => [
                (
                  item: const EquipmentItem(
                    id: 'hand',
                    name: 'Shearwater Perdix 2',
                    type: EquipmentType.computer,
                  ),
                  computers: const <DiveComputer>[],
                ),
                (
                  item: const EquipmentItem(
                    id: 'gear-c1',
                    name: 'Perdix 2 Ti',
                    type: EquipmentType.computer,
                  ),
                  computers: [perdix],
                ),
              ],
            ),
            allDiveComputersProvider.overrideWith((ref) async => [perdix]),
            computerItemMergerProvider.overrideWithValue(merger),
          ],
          child: const DeviceListPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('enter_selection')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_select_all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_action_merge')));
      await tester.pumpAndSettle();

      expect(find.text('Added by hand'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('merge_keep_hand')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('merge_confirm')));
      await tester.pumpAndSettle();

      expect(merger.keptItemId, 'hand');
      expect(merger.itemIds, ['hand', 'gear-c1']);
    });
    testWidgets("is disabled with another diver's shared computer checked", (
      tester,
    ) async {
      final mine = _makeComputer(id: 'c1', name: 'Petrel 3');
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            computerItemsProvider.overrideWith(
              (ref) async => [
                (
                  item: const EquipmentItem(
                    id: 'gear-c1',
                    diverId: 'me',
                    name: 'Petrel 3',
                    type: EquipmentType.computer,
                  ),
                  computers: [mine],
                ),
                (
                  item: const EquipmentItem(
                    id: 'theirs',
                    diverId: 'wife',
                    name: 'Teric',
                    type: EquipmentType.computer,
                  ),
                  computers: const <DiveComputer>[],
                ),
              ],
            ),
            allDiveComputersProvider.overrideWith((ref) async => [mine]),
            validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
            computerItemMergerProvider.overrideWithValue(merger),
          ],
          child: const DeviceListPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('enter_selection')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_select_all')));
      await tester.pumpAndSettle();

      final mergeButton = find.byKey(const ValueKey('selection_action_merge'));
      expect(tester.widget<IconButton>(mergeButton).onPressed, isNull);
    });
  });
}
