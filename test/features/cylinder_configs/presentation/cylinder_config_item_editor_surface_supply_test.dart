import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';
import 'package:submersion/features/cylinder_configs/presentation/widgets/cylinder_config_item_editor.dart';
import 'package:submersion/features/cylinder_configs/presentation/widgets/cylinder_config_transmitter_field.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_preset_dropdown.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';

import '../../../helpers/test_app.dart';

/// A configuration's Surface Supply item asks only for what a hose has
/// (issue #5753): no preset, size or transmitter.
void main() {
  final now = DateTime.utc(2026, 12, 19);
  const metric = UnitFormatter(
    AppSettings(volumeUnit: VolumeUnit.liters, pressureUnit: PressureUnit.bar),
  );

  Widget host(
    TankRole role, {
    String? transmitter,
    Set<String> taken = const {},
    ValueChanged<CylinderConfigItem>? onChanged,
  }) => testApp(
    locale: const Locale('en'),
    overrides: [
      tankPresetsProvider.overrideWith(
        (ref) async => const <TankPresetEntity>[],
      ),
      activeEquipmentProvider.overrideWith((ref) async => const []),
      leftKitEquipmentProvider.overrideWith((ref) async => const []),
    ],
    child: SingleChildScrollView(
      child: CylinderConfigItemEditor(
        item: CylinderConfigItem(
          id: 'i1',
          configId: 'c1',
          tankRole: role,
          transmitterEquipmentId: transmitter,
          createdAt: now,
          updatedAt: now,
        ),
        number: 1,
        units: metric,
        takenTransmitters: taken,
        onChanged: onChanged ?? (_) {},
        onRemove: () {},
      ),
    ),
  );

  Finder field(String label) => find.widgetWithText(TextField, label);

  testWidgets('a hose item hides preset, size and transmitter', (tester) async {
    await tester.pumpWidget(host(TankRole.surfaceSupply));
    await tester.pumpAndSettle();

    expect(find.byType(TankPresetDropdown), findsNothing);
    expect(field('Volume'), findsNothing);
    expect(field('Working Pressure'), findsNothing);
    expect(find.byType(CylinderConfigTransmitterField), findsNothing);
    expect(find.byType(DropdownButtonFormField<TankRole>), findsOneWidget);
    expect(field('O2'), findsOneWidget);
    // Its label is offered as what it is, not as a numbered cylinder.
    expect(find.text('Cylinder 1'), findsNothing);
  });

  testWidgets('a transmitter taken while it was a hose is given up', (
    tester,
  ) async {
    // A hose's transmitter no longer counts as taken (issue #5753), so
    // another cylinder may take it; turned back into a cylinder, this item
    // gives it up rather than share it.
    final changes = <CylinderConfigItem>[];
    await tester.pumpWidget(
      host(
        TankRole.surfaceSupply,
        transmitter: 'tx',
        taken: {'tx'},
        onChanged: changes.add,
      ),
    );
    await tester.pumpAndSettle();
    tester
        .widget<DropdownButtonFormField<TankRole>>(
          find.byType(DropdownButtonFormField<TankRole>),
        )
        .onChanged!(TankRole.pony);
    await tester.pumpAndSettle();

    expect(changes.last.tankRole, TankRole.pony);
    expect(changes.last.transmitterEquipmentId, isNull);
  });

  testWidgets('a cylinder item keeps them', (tester) async {
    await tester.pumpWidget(host(TankRole.pony));
    await tester.pumpAndSettle();

    expect(find.byType(TankPresetDropdown), findsOneWidget);
    expect(field('Volume'), findsOneWidget);
    expect(find.byType(CylinderConfigTransmitterField), findsOneWidget);
  });

  testWidgets('a cylinder item\'s preset can be cleared', (tester) async {
    await tester.pumpWidget(host(TankRole.pony));
    await tester.pumpAndSettle();
    final dropdown = tester.widget<TankPresetDropdown>(
      find.byType(TankPresetDropdown),
    );
    // Choosing no preset clears it; a cylinder pick does nothing here.
    dropdown.onPresetChanged(null);
    dropdown.onCylinderChosen(
      const EquipmentItem(id: 'c', name: 'AL80', type: EquipmentType.tank),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TankPresetDropdown>(find.byType(TankPresetDropdown))
          .presetName,
      isNull,
    );
  });
}
