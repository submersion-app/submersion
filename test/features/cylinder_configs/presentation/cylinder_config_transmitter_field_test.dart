import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/cylinder_configs/presentation/widgets/cylinder_config_transmitter_field.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';

import '../../../helpers/test_app.dart';

/// The transmitter on a saved cylinder (issue #5323): the diver's
/// Transmitter gear items, each once per configuration.
void main() {
  const gps = EquipmentItem(
    id: 'gps',
    name: 'Swift GPS',
    type: EquipmentType.transmitter,
  );
  const swift = EquipmentItem(
    id: 'swift',
    name: 'Swift',
    type: EquipmentType.transmitter,
  );
  const reg = EquipmentItem(
    id: 'reg',
    name: 'Apeks',
    type: EquipmentType.regulator,
  );

  const old = EquipmentItem(
    id: 'old',
    name: 'Old Swift',
    type: EquipmentType.transmitter,
    status: EquipmentStatus.retired,
  );
  const sold = EquipmentItem(
    id: 'sold',
    name: 'Sold Swift',
    type: EquipmentType.transmitter,
    status: EquipmentStatus.sold,
  );

  const rentals = [
    EquipmentItem(
      id: 'rent',
      name: 'Shop Swift',
      type: EquipmentType.transmitter,
      status: EquipmentStatus.rental,
      isActive: false,
    ),
    EquipmentItem(
      id: 'rent2',
      name: 'Club Swift',
      type: EquipmentType.transmitter,
      status: EquipmentStatus.rental,
      isActive: false,
    ),
  ];

  late String? chosen;

  Widget host({String? selected, Set<String> taken = const {}}) {
    chosen = selected;
    return testApp(
      locale: const Locale('en'),
      overrides: [
        activeEquipmentProvider.overrideWith((ref) async => [gps, swift, reg]),
        leftKitEquipmentProvider.overrideWith((ref) async => [old, sold]),
        allEquipmentProvider.overrideWith(
          (ref) async => [gps, swift, reg, old, sold, ...rentals],
        ),
      ],
      child: CylinderConfigTransmitterField(
        transmitterEquipmentId: selected,
        taken: taken,
        onChanged: (id) => chosen = id,
      ),
    );
  }

  testWidgets('offers the transmitters, and only them', (tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(CylinderConfigTransmitterField.fieldKey));
    await tester.pumpAndSettle();

    expect(find.text('Swift GPS').hitTestable(), findsOneWidget);
    expect(find.text('Swift').hitTestable(), findsOneWidget);
    expect(find.text('Apeks'), findsNothing);

    await tester.tap(find.text('Swift GPS').hitTestable());
    await tester.pumpAndSettle();
    expect(chosen, 'gps');
  });

  testWidgets('leaves out a transmitter another cylinder names', (
    tester,
  ) async {
    await tester.pumpWidget(host(taken: {'gps'}));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(CylinderConfigTransmitterField.fieldKey));
    await tester.pumpAndSettle();

    expect(find.text('Swift GPS'), findsNothing);
    expect(find.text('Swift').hitTestable(), findsOneWidget);
  });

  testWidgets('shows the one chosen, and None clears it', (tester) async {
    await tester.pumpWidget(host(selected: 'swift'));
    await tester.pumpAndSettle();
    expect(find.text('Swift'), findsOneWidget);

    await tester.tap(find.byKey(CylinderConfigTransmitterField.fieldKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('None').hitTestable());
    await tester.pumpAndSettle();
    expect(chosen, isNull);
  });

  testWidgets('a retired transmitter shows only on the cylinder that names '
      'it, marked retired', (tester) async {
    await tester.pumpWidget(host(selected: 'old'));
    await tester.pumpAndSettle();
    // The name and its muted status share one line.
    expect(
      find.textContaining('Old Swift', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('Retired', findRichText: true), findsOneWidget);

    await tester.tap(find.byKey(CylinderConfigTransmitterField.fieldKey));
    await tester.pumpAndSettle();
    expect(find.text('Sold Swift'), findsNothing);
  });

  testWidgets('one not kept with the diver\'s gear shows on the cylinder that '
      'names it, marked not owned (#3326)', (tester) async {
    await tester.pumpWidget(host(selected: 'rent'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Shop Swift · Not owned', findRichText: true),
      findsOneWidget,
    );

    await tester.tap(find.byKey(CylinderConfigTransmitterField.fieldKey));
    await tester.pumpAndSettle();
    expect(find.textContaining('Club Swift', findRichText: true), findsNothing);
  });

  testWidgets('a cylinder naming no transmitter offers no retired one', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(CylinderConfigTransmitterField.fieldKey));
    await tester.pumpAndSettle();

    expect(find.textContaining('Old Swift', findRichText: true), findsNothing);
  });
}
