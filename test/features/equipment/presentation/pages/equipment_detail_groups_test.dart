import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

import '../../../../helpers/test_database.dart';
import 'equipment_detail_page_unlock_harness.dart';

/// The gear item's Details card reads as named groups (issue #6209): About,
/// Specification and Purchase, each with the rows it had in the one list,
/// in the order they had.
const _en = Locale('en');

EquipmentAttribute _attr(String key, String text, {bool custom = false}) =>
    EquipmentAttribute(
      id: 'a-$key',
      equipmentId: 'g1',
      key: key,
      isCustom: custom,
      valueText: text,
    );

void main() {
  final mask = EquipmentItem(
    id: 'g1',
    name: 'Radical',
    type: EquipmentType.mask,
    brand: 'XDEEP',
    model: 'Radical',
    purchaseDate: DateTime(2024, 3, 9),
    purchasePrice: 89,
    purchaseCurrency: 'USD',
    attributes: [
      _attr('lens_config', 'frameless'),
      _attr('Identifier', 'Black strap', custom: true),
    ],
    createdAt: DateTime(2024, 3, 9),
  );

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
  });
  tearDown(tearDownTestDatabase);

  Offset at(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text));

  testWidgets('a phone shows the three groups stacked, rows in their order', (
    tester,
  ) async {
    await pumpGearPage(
      tester,
      item: mask,
      locale: _en,
      size: const Size(390, 3000),
    );

    final order = [
      'About',
      'Status',
      'Brand',
      'Model',
      'Specification',
      'Lens',
      'Identifier',
      'Purchase',
      'Purchase Date',
      'Purchase Price',
    ];
    for (var i = 1; i < order.length; i++) {
      expect(
        at(tester, order[i]).dy,
        greaterThan(at(tester, order[i - 1]).dy),
        reason: '${order[i]} after ${order[i - 1]}',
      );
      expect(at(tester, order[i]).dx, at(tester, 'About').dx);
    }
  });

  testWidgets('a wide card puts Specification beside About and Purchase', (
    tester,
  ) async {
    // Content 1248: a 380 rail, so a main column of 852 and a card 820
    // inside its padding, which is two columns.
    await pumpGearPage(
      tester,
      item: mask,
      locale: _en,
      size: const Size(1280, 2400),
    );

    expect(at(tester, 'Specification').dy, at(tester, 'About').dy);
    expect(at(tester, 'Specification').dx, greaterThan(at(tester, 'Brand').dx));
    expect(at(tester, 'Purchase').dx, at(tester, 'About').dx);
    expect(at(tester, 'Purchase').dy, greaterThan(at(tester, 'Model').dy));
    expect(at(tester, 'Lens').dx, at(tester, 'Specification').dx);
  });

  testWidgets('an item with only About rows shows no group heading', (
    tester,
  ) async {
    await pumpGearPage(tester, locale: _en);

    expect(find.text('Status'), findsOneWidget);
    expect(find.text('About'), findsNothing);
    expect(find.text('Specification'), findsNothing);
    expect(find.text('Purchase'), findsNothing);
  });

  testWidgets('gear the diver does not own has no Purchase group', (
    tester,
  ) async {
    await pumpGearPage(
      tester,
      item: mask.copyWith(status: EquipmentStatus.rental),
      locale: _en,
    );

    expect(find.text('Purchase'), findsNothing);
    expect(find.text('Purchase Price'), findsNothing);
    expect(find.text('Specification'), findsOneWidget);
  });

  testWidgets('a custom field alone makes a Specification group', (
    tester,
  ) async {
    await pumpGearPage(
      tester,
      item: apex.copyWith(attributes: [_attr('Strap', 'Bungee', custom: true)]),
      locale: _en,
    );

    expect(find.text('About'), findsOneWidget);
    expect(find.text('Specification'), findsOneWidget);
    expect(at(tester, 'Strap').dy, greaterThan(at(tester, 'Specification').dy));
  });
}
