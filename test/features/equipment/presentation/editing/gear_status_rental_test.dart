import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_details_editor.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// Rental in the Details card's Status field (issue #5838).
void main() {
  const helper =
      "Gear you dive but don't own. It has no service clocks, location or "
      'purchase details.';

  const suit = EquipmentItem(
    id: 'g1',
    name: '7mm wetsuit',
    type: EquipmentType.wetsuit,
  );

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
  });
  tearDown(tearDownTestDatabase);

  Future<EditSession<EquipmentItem>> pumpEditor(
    WidgetTester tester,
    EquipmentItem item,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 2600);
    addTearDown(tester.view.reset);
    final session = EditSession(item);
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          activeEquipmentProvider.overrideWith(
            (ref) => Future.value(const <EquipmentItem>[]),
          ),
          equipmentDiveCountProvider(item.id).overrideWith((ref) async => 3),
          equipmentTripCountProvider(item.id).overrideWith((ref) async => 1),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: GearItemDetailsEditor(session: session),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  final statusField = find.byKey(const ValueKey('gear-edit-status'));

  testWidgets('the status list offers Rental right after Spare', (
    tester,
  ) async {
    await pumpEditor(tester, suit);
    final items = tester
        .widget<DropdownButton<EquipmentStatus>>(
          find.descendant(
            of: statusField,
            matching: find.byType(DropdownButton<EquipmentStatus>),
          ),
        )
        .items!
        .map((i) => i.value)
        .toList();
    expect(
      items.indexOf(EquipmentStatus.rental),
      items.indexOf(EquipmentStatus.spare) + 1,
    );
  });

  testWidgets('picking Rental explains it, and keeps the item in the kit', (
    tester,
  ) async {
    final session = await pumpEditor(tester, suit);
    expect(find.text(helper), findsNothing);

    await tester.tap(statusField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rental').last);
    await tester.pumpAndSettle();

    expect(find.text(helper), findsOneWidget);
    expect(session.valueOf(gearStatusField), EquipmentStatus.rental);
    expect(session.working.isActive, isTrue);
  });

  group('purchase details', () {
    final purchaseDate = find.byKey(const ValueKey('gear-edit-purchase-date'));
    final price = find.byKey(const ValueKey('equipment-purchase-price'));

    testWidgets('are offered for the diver\'s own gear', (tester) async {
      await pumpEditor(tester, suit);

      expect(find.text('Purchase Information'), findsOneWidget);
      expect(purchaseDate, findsOneWidget);
      expect(price, findsOneWidget);
    });

    testWidgets('are not offered for a rental, and what is stored stays', (
      tester,
    ) async {
      final bought = suit.copyWith(
        purchaseDate: DateTime(2024, 5, 1),
        purchasePrice: 180,
      );
      final session = await pumpEditor(tester, bought);
      expect(find.text('Owned For'), findsOneWidget);

      await tester.tap(statusField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rental').last);
      await tester.pumpAndSettle();

      expect(find.text('Purchase Information'), findsNothing);
      expect(purchaseDate, findsNothing);
      expect(price, findsNothing);
      expect(find.text('Owned For'), findsNothing);
      expect(session.working.purchaseDate, DateTime(2024, 5, 1));
      expect(session.working.purchasePrice, 180);
    });
  });

  testWidgets('the explanation goes when another status is picked', (
    tester,
  ) async {
    await pumpEditor(tester, suit.copyWith(status: EquipmentStatus.rental));
    expect(find.text(helper), findsOneWidget);

    await tester.tap(statusField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Active').last);
    await tester.pumpAndSettle();

    expect(find.text(helper), findsNothing);
  });
}
