import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_details_section.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// Issue #5785: the Details card says how the dive's rebreather was worn,
/// read from the rebreather item the dive carries.
void main() {
  GearLink rebreather(String id, String mount) => GearLink(
    item: EquipmentItem(
      id: id,
      name: id,
      type: EquipmentType.rebreather,
      attributes: [
        EquipmentAttribute(
          id: 'a-$id',
          equipmentId: id,
          key: 'mount_configuration',
          valueText: mount,
        ),
      ],
    ),
  );

  Dive diveWith(DiveMode mode, List<GearLink> gear) =>
      createTestDiveWithBottomTime().copyWith(diveMode: mode, gear: gear);

  Future<void> pumpSection(WidgetTester tester, Dive dive) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          computersForDiveProvider(dive.id).overrideWith((ref) async => []),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: DiveDetailsSection(dive: dive)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('ccr dive with a sidemount rebreather shows the mount', (
    tester,
  ) async {
    await pumpSection(
      tester,
      diveWith(DiveMode.ccr, [rebreather('r1', 'sidemount')]),
    );
    expect(find.text('Rebreather Mount'), findsOneWidget);
    expect(find.text('Sidemount'), findsOneWidget);
  });

  testWidgets('scr dive shows a chest mount', (tester) async {
    await pumpSection(
      tester,
      diveWith(DiveMode.scr, [rebreather('r1', 'chest')]),
    );
    expect(find.text('Rebreather Mount'), findsOneWidget);
    expect(find.text('Chest mount'), findsOneWidget);
  });

  testWidgets('two rebreathers list both mounts', (tester) async {
    await pumpSection(
      tester,
      diveWith(DiveMode.ccr, [
        rebreather('r1', 'back'),
        rebreather('r2', 'sidemount'),
      ]),
    );
    expect(find.text('Back mount, Sidemount'), findsOneWidget);
  });

  // The card counts a dive with a Diluent or Oxygen supply cylinder as a
  // rebreather dive whatever its mode, so its bar opens a dive that shows
  // the row too.
  testWidgets('oc dive with a diluent cylinder shows the row', (tester) async {
    await pumpSection(
      tester,
      diveWith(DiveMode.oc, [rebreather('r1', 'sidemount')]).copyWith(
        tanks: const [
          DiveTank(id: 't1', role: TankRole.diluent, gasMix: GasMix()),
        ],
      ),
    );
    expect(find.text('Rebreather Mount'), findsOneWidget);
  });

  testWidgets('oc dive hides the row', (tester) async {
    await pumpSection(
      tester,
      diveWith(DiveMode.oc, [rebreather('r1', 'sidemount')]),
    );
    expect(find.text('Rebreather Mount'), findsNothing);
  });

  testWidgets('ccr dive with no rebreather item hides the row', (tester) async {
    await pumpSection(tester, diveWith(DiveMode.ccr, const []));
    expect(find.text('Rebreather Mount'), findsNothing);
  });
}
