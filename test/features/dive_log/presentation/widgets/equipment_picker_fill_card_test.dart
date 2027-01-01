import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/equipment_picker_sheet.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/models/equipment_arrangement.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_arrangement_provider.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';

import '../../../../helpers/fill_cards.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// A fill card (issue #6093) is not gear worn on a dive, but it can be
/// packed for a trip or lent.
void main() {
  Future<void> pump(WidgetTester tester, {bool? offerFillCards}) async {
    const gear = [
      EquipmentItem(id: 'r', name: 'My reg', type: EquipmentType.regulator),
      EquipmentItem(id: 'b', name: 'Spare cell', type: EquipmentType.battery),
    ];
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          activeEquipmentProvider.overrideWith(
            (ref) async => [...gear, fillCard(name: 'My card')],
          ),
          fillCardUsagesProvider.overrideWith((ref) async => const {}),
          equipmentArrangementProvider.overrideWithValue(
            EquipmentArrangement.defaults.copyWith(groupByType: false),
          ),
          equipmentRollupClockProvider.overrideWith((ref) async => const {}),
        ],
        child: EquipmentPickerSheet(
          scrollController: ScrollController(),
          selectedEquipmentIds: const {},
          offerFillCards: offerFillCards ?? false,
          onEquipmentSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a dive is not offered a card, and still offered a battery', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('My reg'), findsOneWidget);
    expect(find.text('Spare cell'), findsOneWidget);
    expect(find.text('My card'), findsNothing);
  });

  testWidgets('a caller that packs or lends gear can offer it', (tester) async {
    await pump(tester, offerFillCards: true);
    expect(find.text('My card'), findsOneWidget);
  });
}
