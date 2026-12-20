import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/gear_display_names.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/gear/trip_gear_alert_sheet.dart';

import '../../../../../helpers/mock_providers.dart';
import '../../../../../helpers/test_app.dart';

/// The trip gear sheet names a same-named item with what tells it apart,
/// under its name (issue #5622).
void main() {
  Future<void> openSheet(
    WidgetTester tester,
    EquipmentItem item,
    Map<String, GearAlertName> names,
  ) async {
    final base = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...base,
          gearDisplayNamesProvider.overrideWith((ref) async => names),
        ],
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showTripGearAlertSheet(context, item: item, alerts: const []),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the marks under the name', (tester) async {
    const tank = EquipmentItem(
      id: 'a',
      name: 'HP100',
      type: EquipmentType.tank,
      serialNumber: '111',
    );
    await openSheet(tester, tank, {
      'a': const GearAlertName('HP100', [GearSerialMark('111')]),
    });
    expect(find.text('HP100'), findsOneWidget);
    expect(find.text('S/N 111'), findsOneWidget);
  });

  testWidgets('an item the map does not hold keeps its plain name', (
    tester,
  ) async {
    const retired = EquipmentItem(
      id: 'r',
      name: 'Old reg',
      type: EquipmentType.regulator,
    );
    await openSheet(tester, retired, const {});
    expect(find.text('Old reg'), findsOneWidget);
    expect(find.textContaining('S/N'), findsNothing);
  });
}
