import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_location_card.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_clocks_card.dart';

import '../../../../helpers/test_database.dart';
import 'equipment_detail_page_unlock_harness.dart';

/// The item page of rental gear (issue #5838): what the diver dives but
/// does not own shows its own values and none of the upkeep.
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  final owned = EquipmentItem(
    id: 'g1',
    name: 'Shop regulator',
    type: EquipmentType.regulator,
    brand: 'Aqualung',
    purchaseDate: DateTime(2026, 3, 2),
    purchasePrice: 250,
    createdAt: DateTime(2026, 3, 2),
  );
  final rental = owned.copyWith(status: EquipmentStatus.rental);

  testWidgets('owned gear shows its service, location and purchase', (
    tester,
  ) async {
    await pumpGearPage(tester, item: owned);

    expect(find.byType(ServiceClocksCard), findsOneWidget);
    expect(find.byType(EquipmentLocationCard), findsOneWidget);
    expect(find.text('Purchase Date'), findsOneWidget);
    expect(find.text('Purchase Price'), findsOneWidget);
    expect(find.text('Owned For'), findsOneWidget);
    expect(find.text('Gear passport'), findsOneWidget);
    expect(find.text('No service recorded'), findsOneWidget);
    expect(find.widgetWithText(Chip, 'Not owned'), findsNothing);
  });

  testWidgets('a rental says so and keeps its own values', (tester) async {
    await pumpGearPage(tester, item: rental);

    expect(find.widgetWithText(Chip, 'Not owned'), findsOneWidget);
    expect(find.text('Aqualung'), findsOneWidget);
  });

  testWidgets('a rental has no service, location or passport card', (
    tester,
  ) async {
    await pumpGearPage(tester, item: rental);

    expect(find.byType(ServiceClocksCard), findsNothing);
    expect(find.byType(EquipmentLocationCard), findsNothing);
    expect(find.text('Gear passport'), findsNothing);
    expect(find.text('No service recorded'), findsNothing);
  });

  testWidgets('a rental shows no purchase details, though they stay stored', (
    tester,
  ) async {
    await pumpGearPage(tester, item: rental);

    expect(find.text('Purchase Date'), findsNothing);
    expect(find.text('Purchase Price'), findsNothing);
    expect(find.text('Owned For'), findsNothing);
  });
}
