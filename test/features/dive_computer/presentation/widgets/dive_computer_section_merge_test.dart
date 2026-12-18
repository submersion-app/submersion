import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_item_merge_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/dive_computer_section.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/device_item_providers.dart';

import '../../../../helpers/fake_computer_item_merger.dart';
import '../../../../helpers/test_app.dart';

/// A Dive Computer item added by hand offers Merge on its Connect card
/// (issue #5840): it is usually the duplicate of a downloaded computer.
void main() {
  const hand = EquipmentItem(
    id: 'hand',
    name: 'Shearwater Perdix 2',
    type: EquipmentType.computer,
  );

  Future<void> pump(
    WidgetTester tester,
    List<ComputerItem> items, {
    String? activeDiverId,
  }) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          computersForEquipmentProvider(
            'hand',
          ).overrideWith((ref) async => const <DiveComputer>[]),
          computerItemsProvider.overrideWith((ref) async => items),
          validatedCurrentDiverIdProvider.overrideWith(
            (ref) async => activeDiverId,
          ),
          computerItemMergerProvider.overrideWithValue(
            FakeComputerItemMerger(),
          ),
        ],
        child: const SingleChildScrollView(
          child: DiveComputerSection(equipmentId: 'hand'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a hand-added item offers Merge with the downloaded one', (
    tester,
  ) async {
    final perdix = DiveComputer(
      id: 'c1',
      name: 'Perdix 2 Ti',
      equipmentId: 'gear-c1',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await pump(tester, [
      (item: hand, computers: const <DiveComputer>[]),
      (
        item: const EquipmentItem(
          id: 'gear-c1',
          name: 'Perdix 2 Ti',
          type: EquipmentType.computer,
        ),
        computers: [perdix],
      ),
    ]);

    await tester.tap(find.byKey(const ValueKey('connect_card_merge')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('merge_pick_gear-c1')), findsOneWidget);
  });

  testWidgets('with no other computer item the picker says so', (tester) async {
    await pump(tester, [(item: hand, computers: const <DiveComputer>[])]);

    await tester.tap(find.byKey(const ValueKey('connect_card_merge')));
    await tester.pumpAndSettle();

    expect(
      find.text('There are no other computers to merge with.'),
      findsOneWidget,
    );
  });
  testWidgets('a Wanted item added by hand offers no Merge', (tester) async {
    // The Dive Computers list, and so the merge, leaves it out.
    await pump(tester, const []);

    expect(find.byKey(const ValueKey('connect_card_merge')), findsNothing);
  });

  testWidgets("another diver's shared computer offers no Merge", (
    tester,
  ) async {
    await pump(tester, [
      (item: hand.copyWith(diverId: 'wife'), computers: const <DiveComputer>[]),
    ], activeDiverId: 'me');

    expect(find.byKey(const ValueKey('connect_card_merge')), findsNothing);
  });
}
