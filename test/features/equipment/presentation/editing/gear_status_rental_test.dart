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

  // A retired rental keeps Rental underneath, as an item retired by
  // is_active alone keeps its status, so reactivating it brings Rental back.
  test('retiring a rental in the editor keeps it a rental underneath', () {
    final rental = gearStatusField.write(suit, EquipmentStatus.rental);
    final retired = gearStatusField.write(rental, EquipmentStatus.retired);

    expect(retired.status, EquipmentStatus.rental);
    expect(retired.isActive, isFalse);
    expect(gearStatusField.read(retired), EquipmentStatus.retired);

    final back = gearStatusField.write(retired, EquipmentStatus.rental);
    expect(back.status, EquipmentStatus.rental);
    expect(back.isActive, isTrue);
    expect(
      gearStatusField.write(retired, EquipmentStatus.active).status,
      EquipmentStatus.active,
    );
  });

  test('retiring owned gear in the editor still stores Retired', () {
    final retired = gearStatusField.write(suit, EquipmentStatus.retired);
    expect(retired.status, EquipmentStatus.retired);
    expect(retired.isActive, isFalse);
  });

  testWidgets('a retired rental reads Retired, with no rental note', (
    tester,
  ) async {
    await pumpEditor(
      tester,
      const EquipmentItem(
        id: 'g1',
        name: '7mm wetsuit',
        type: EquipmentType.wetsuit,
        status: EquipmentStatus.rental,
        isActive: false,
      ),
    );

    expect(
      find.descendant(of: statusField, matching: find.text('Retired')),
      findsOneWidget,
    );
    expect(find.text(helper), findsNothing);
  });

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
