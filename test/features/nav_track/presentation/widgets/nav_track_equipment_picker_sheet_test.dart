import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/not_owned_gear_provider.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_equipment_picker_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

const _mine = EquipmentItem(
  id: 'mine',
  name: 'My scooter',
  type: EquipmentType.dpv,
);

NotOwnedGear _rental(String id, String name, EquipmentType type) => (
  item: EquipmentItem(
    id: id,
    name: name,
    type: type,
    status: EquipmentStatus.rental,
    isActive: false,
  ),
  dives: 1,
  lastDive: DateTime.utc(2026, 12, 3),
);

void main() {
  Future<List<EquipmentItem?>> pump(
    WidgetTester tester, {
    bool rentalsFail = false,
  }) async {
    final chosen = <EquipmentItem?>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeEquipmentProvider.overrideWith((ref) async => const [_mine]),
          notOwnedGearProvider.overrideWith(
            (ref, _) async => rentalsFail
                ? throw StateError('disk full')
                : [
                    _rental('dpv', 'Rented scooter', EquipmentType.dpv),
                    _rental('fins', 'Rented fins', EquipmentType.fins),
                  ],
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: NavTrackEquipmentPickerSheet(
              scrollController: ScrollController(),
              selectedEquipmentId: null,
              onEquipmentSelected: chosen.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return chosen;
  }

  testWidgets('a rented scooter follows the diver\'s own (#3326)', (
    tester,
  ) async {
    final chosen = await pump(tester);

    expect(
      tester.getTopLeft(find.text('Rented scooter')).dy,
      greaterThan(tester.getTopLeft(find.text('My scooter')).dy),
    );
    expect(find.textContaining('Not owned'), findsOneWidget);
    // Of no use to a route, whoever owns them.
    expect(find.text('Rented fins'), findsNothing);

    await tester.tap(find.text('Rented scooter'));
    expect(chosen.single!.id, 'dpv');
  });

  testWidgets('rentals that cannot be read leave the diver\'s own', (
    tester,
  ) async {
    await pump(tester, rentalsFail: true);
    expect(find.text('My scooter'), findsOneWidget);
    expect(find.text('Rented scooter'), findsNothing);
  });
}
