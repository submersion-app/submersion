import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';

import 'dive_center_detail_page_unlock_harness.dart';

/// A dive centre's page lists the gear the diver sold to it (issue #6254),
/// after the gear bought there.
void main() {
  EquipmentItem gear(
    String name, {
    String? seller,
    String? buyer,
    EquipmentStatus status = EquipmentStatus.active,
  }) => EquipmentItem(
    id: name,
    name: name,
    type: EquipmentType.regulator,
    status: status,
    sellerDiveCenterId: seller,
    buyerDiveCenterId: buyer,
  );

  Future<void> pump(WidgetTester tester, List<EquipmentItem> gear) async {
    await pumpDiveCenterPage(
      tester,
      extraOverrides: [allEquipmentProvider.overrideWith((ref) async => gear)],
    );
  }

  testWidgets('gear sold here is listed after gear bought here', (
    tester,
  ) async {
    await pump(tester, [
      gear('XTX50', seller: reefDivers.id),
      gear('Evolve', buyer: reefDivers.id, status: EquipmentStatus.sold),
    ]);
    expect(find.text('Evolve'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Bought here')).dy,
      lessThan(tester.getTopLeft(find.text('Sold here')).dy),
    );
  });

  testWidgets('a centre that bought nothing shows no trace of it', (
    tester,
  ) async {
    await pump(tester, [gear('XTX50', seller: reefDivers.id)]);
    expect(find.text('Sold here'), findsNothing);
  });
}
