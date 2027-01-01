import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_details_editor.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// What a gear item sold for and to whom, entered under the status in the
/// Details card (issue #6254).
void main() {
  final t = DateTime(2025);
  final anna = Buddy(id: 'b1', name: 'Anna Berg', createdAt: t, updatedAt: t);
  const regulator = EquipmentItem(
    id: 'g1',
    name: 'Apex',
    type: EquipmentType.regulator,
    purchasePrice: 640,
    purchaseCurrency: 'EUR',
  );
  final sold = regulator.copyWith(
    status: EquipmentStatus.sold,
    isActive: false,
  );

  final price = find.byKey(const ValueKey('gear-edit-sale-price'));
  final currency = find.byKey(const ValueKey('gear-edit-sale-currency'));
  final buyer = find.byKey(const ValueKey('gear-edit-buyer'));
  final buyerChip = find.byKey(const ValueKey('gear-edit-buyer-chip'));

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
  });
  tearDown(tearDownTestDatabase);

  Future<EditSession<EquipmentItem>> pumpEditor(
    WidgetTester tester,
    EquipmentItem item, {
    Size size = const Size(800, 2600),
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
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
          allBuddiesProvider.overrideWith((ref) async => [anna]),
          allDiveCentersProvider.overrideWith(
            (ref) async => const <DiveCenter>[],
          ),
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

  Future<void> pickStatus(WidgetTester tester, String label) async {
    await tester.tap(find.byKey(const ValueKey('gear-edit-status')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('the sale shows for Sold only, between date and purchase', (
    tester,
  ) async {
    await pumpEditor(tester, regulator);
    for (final status in ['Active', 'Retired', 'Lost']) {
      if (status != 'Active') await pickStatus(tester, status);
      expect(price, findsNothing, reason: status);
      expect(currency, findsNothing, reason: status);
      expect(buyer, findsNothing, reason: status);
    }

    await pickStatus(tester, 'Sold');
    double top(Finder f) => tester.getTopLeft(f).dy;
    expect(find.text('Sale Price'), findsOneWidget);
    expect(find.text('Buyer'), findsOneWidget);
    expect(
      top(find.byKey(const ValueKey('gear-edit-ownership-end'))),
      lessThan(top(price)),
    );
    expect(top(price), lessThan(top(buyer)));
    expect(
      top(buyer),
      lessThan(top(find.byKey(const ValueKey('equipment-purchase-price')))),
    );
  });

  group('sale currency', () {
    String shown(WidgetTester tester) => tester
        .widget<TextField>(
          find.descendant(of: currency, matching: find.byType(TextField)),
        )
        .controller!
        .text;
    final purchaseCurrency = find.byWidgetPredicate(
      (w) =>
          w is DropdownMenu<String> &&
          w.key != const ValueKey('gear-edit-sale-currency'),
    );
    Finder textIn(Finder f) =>
        find.descendant(of: f, matching: find.byType(TextField));

    testWidgets('follows the purchase until one is picked', (tester) async {
      final session = await pumpEditor(tester, sold);
      expect(shown(tester), 'EUR');

      await tester.enterText(textIn(purchaseCurrency), 'SEK');
      await tester.pumpAndSettle();
      expect(shown(tester), 'SEK');

      await tester.enterText(price, '100');
      await tester.pumpAndSettle();
      expect(session.working.salePrice, 100);
      expect(session.working.saleCurrency, shown(tester));
    });

    testWidgets('stays as picked when the purchase changes', (tester) async {
      final session = await pumpEditor(tester, sold);
      await tester.enterText(textIn(currency), 'GBP');
      await tester.pumpAndSettle();
      await tester.enterText(textIn(purchaseCurrency), 'SEK');
      await tester.pumpAndSettle();
      expect(shown(tester), 'GBP');

      await tester.enterText(price, '100');
      await tester.pumpAndSettle();
      expect(session.working.saleCurrency, 'GBP');
    });

    testWidgets('picked before a price, it survives Sold, Retired, Sold', (
      tester,
    ) async {
      final session = await pumpEditor(tester, sold);
      await tester.enterText(textIn(currency), 'GBP');
      await tester.pumpAndSettle();

      await pickStatus(tester, 'Retired');
      await pickStatus(tester, 'Sold');
      expect(shown(tester), 'GBP');
      expect(session.isDirty, isFalse);

      await tester.enterText(price, '100');
      await tester.pumpAndSettle();
      expect(session.working.salePrice, 100);
      expect(session.working.saleCurrency, 'GBP');
    });

    testWidgets('picked after a saved price is blanked, it survives too', (
      tester,
    ) async {
      final session = await pumpEditor(
        tester,
        sold.copyWith(salePrice: 90, saleCurrency: 'EUR'),
      );
      await tester.enterText(price, '');
      await tester.enterText(textIn(currency), 'GBP');
      await tester.pumpAndSettle();

      await pickStatus(tester, 'Retired');
      await pickStatus(tester, 'Sold');
      expect(shown(tester), 'GBP');

      await tester.enterText(price, '100');
      await tester.pumpAndSettle();
      expect(session.working.salePrice, 100);
      expect(session.working.saleCurrency, 'GBP');
    });

    testWidgets('a saved one stays when its price is blanked', (tester) async {
      await pumpEditor(
        tester,
        sold.copyWith(salePrice: 90, saleCurrency: 'GBP'),
      );
      await tester.enterText(price, '');
      await tester.pumpAndSettle();
      expect(shown(tester), 'GBP');

      await pickStatus(tester, 'Retired');
      await pickStatus(tester, 'Sold');
      expect(shown(tester), 'GBP');
    });

    testWidgets('picked back to the purchase currency, it follows again', (
      tester,
    ) async {
      await pumpEditor(tester, sold);
      await tester.enterText(textIn(currency), 'GBP');
      await tester.enterText(textIn(currency), 'EUR');
      await tester.enterText(textIn(purchaseCurrency), 'SEK');
      await tester.pumpAndSettle();
      expect(shown(tester), 'SEK');

      await pickStatus(tester, 'Retired');
      await pickStatus(tester, 'Sold');
      expect(shown(tester), 'SEK');
    });
  });

  group('a price synced in while the card is open', () {
    final purchasePrice = find.byKey(
      const ValueKey('equipment-purchase-price'),
    );
    String textOf(WidgetTester tester, Finder field) =>
        tester.widget<TextField>(field).controller!.text;

    /// Moves the caret in every currency field, which picks nothing.
    Future<void> touchCurrencies(WidgetTester tester) async {
      for (final field
          in find
              .descendant(
                of: find.byType(DropdownMenu<String>),
                matching: find.byType(TextField),
              )
              .evaluate()
              .toList()) {
        final controller = (field.widget as TextField).controller!;
        controller.selection = const TextSelection.collapsed(offset: 1);
      }
      await tester.pumpAndSettle();
    }

    testWidgets('shows, and survives a touch of the currency', (tester) async {
      final session = await pumpEditor(tester, sold);
      session.rebase(
        sold.copyWith(purchasePrice: 500, salePrice: 250, saleCurrency: 'EUR'),
      );
      await tester.pumpAndSettle();
      expect(textOf(tester, purchasePrice), '500');
      expect(textOf(tester, price), '250');

      await touchCurrencies(tester);
      expect(session.isDirty, isFalse);
      expect(session.working.purchasePrice, 500);
      expect(session.working.salePrice, 250);
    });

    testWidgets('brings its currency after one was changed and changed back', (
      tester,
    ) async {
      final session = await pumpEditor(tester, regulator);
      final currencyText = find.descendant(
        of: find.byType(DropdownMenu<String>),
        matching: find.byType(TextField),
      );
      await tester.enterText(currencyText, 'SEK');
      await tester.enterText(currencyText, 'EUR');
      await tester.pumpAndSettle();
      expect(session.isDirty, isFalse);

      session.rebase(
        regulator.copyWith(purchasePrice: 500, purchaseCurrency: 'SEK'),
      );
      await tester.pumpAndSettle();
      expect(textOf(tester, purchasePrice), '500');
      expect(textOf(tester, currencyText), 'SEK');

      await tester.enterText(purchasePrice, '510');
      await tester.pumpAndSettle();
      expect(session.working.purchasePrice, 510);
      expect(session.working.purchaseCurrency, 'SEK');
    });

    testWidgets('brings its currency over one picked with no price', (
      tester,
    ) async {
      final session = await pumpEditor(tester, sold);
      final currencyText = find.descendant(
        of: currency,
        matching: find.byType(TextField),
      );
      await tester.enterText(currencyText, 'GBP');
      await tester.pumpAndSettle();

      session.rebase(sold.copyWith(salePrice: 250, saleCurrency: 'SEK'));
      await tester.pumpAndSettle();
      expect(textOf(tester, price), '250');
      expect(textOf(tester, currencyText), 'SEK');

      await tester.enterText(price, '260');
      await tester.pumpAndSettle();
      expect(session.working.salePrice, 260);
      expect(session.working.saleCurrency, 'SEK');
    });

    testWidgets('leaves unreadable text for the diver to fix', (tester) async {
      final session = await pumpEditor(tester, sold);
      await tester.enterText(purchasePrice, '64x');
      session.rebase(sold.copyWith(purchasePrice: 500));
      await tester.pumpAndSettle();
      expect(textOf(tester, purchasePrice), '64x');
      expect(gearDetailsValid(session), isFalse);

      await touchCurrencies(tester);
      expect(session.working.purchasePrice, 500);
    });
  });

  testWidgets('a negative sale price is refused', (tester) async {
    final session = await pumpEditor(tester, sold);
    await tester.enterText(price, '-50');
    await tester.pumpAndSettle();
    expect(session.working.salePrice, isNull);
    expect(gearDetailsValid(session), isFalse);
    expect(find.text('Enter 0 or more'), findsOneWidget);
  });

  testWidgets('typed values come back after Sold, Retired, Sold', (
    tester,
  ) async {
    final session = await pumpEditor(tester, regulator);
    await pickStatus(tester, 'Sold');
    await tester.enterText(price, '250');
    await tester.enterText(buyer, 'Lars Holm');
    await tester.pumpAndSettle();

    await pickStatus(tester, 'Retired');
    expect(price, findsNothing);
    await pickStatus(tester, 'Sold');

    expect(tester.widget<TextField>(price).controller!.text, '250');
    expect(session.working.salePrice, 250);
    expect(session.working.saleCurrency, 'EUR');
    expect(session.working.buyer, 'Lars Holm');
  });

  testWidgets('an unreadable price blocks a save only while it shows', (
    tester,
  ) async {
    final session = await pumpEditor(tester, sold);
    await tester.enterText(price, '25x');
    await tester.pumpAndSettle();
    expect(gearDetailsValid(session), isFalse);

    await pickStatus(tester, 'Retired');
    expect(gearDetailsValid(session), isTrue);

    await pickStatus(tester, 'Sold');
    expect(gearDetailsValid(session), isTrue);
    expect(tester.widget<TextField>(price).controller!.text, isEmpty);
  });

  testWidgets('zero is a price: the gear was given away', (tester) async {
    final session = await pumpEditor(tester, sold);
    await tester.enterText(price, '0');
    await tester.pumpAndSettle();
    expect(session.working.salePrice, 0);
    expect(session.working.saleCurrency, 'EUR');
    expect(session.isDirty, isTrue);
  });

  testWidgets('a decimal comma is read in a comma locale', (tester) async {
    final before = Intl.defaultLocale;
    Intl.defaultLocale = 'de';
    addTearDown(() => Intl.defaultLocale = before);
    final session = await pumpEditor(tester, sold);
    await tester.enterText(price, '249,50');
    await tester.pumpAndSettle();
    expect(session.working.salePrice, 249.5);
  });

  testWidgets('a currency alone is no change, and applies to a price typed '
      'after it', (tester) async {
    final session = await pumpEditor(tester, sold);
    await tester.enterText(
      find.descendant(of: currency, matching: find.byType(TextField)),
      'SEK',
    );
    await tester.pumpAndSettle();
    expect(session.isDirty, isFalse);

    await tester.enterText(price, '1500');
    await tester.pumpAndSettle();
    expect(session.working.saleCurrency, 'SEK');
    // The purchase keeps its own currency.
    expect(session.working.purchaseCurrency, 'EUR');
  });

  testWidgets('with nothing paid, the currency is the diver default', (
    tester,
  ) async {
    final session = await pumpEditor(
      tester,
      const EquipmentItem(
        id: 'g1',
        name: 'Apex',
        type: EquipmentType.regulator,
        status: EquipmentStatus.sold,
        isActive: false,
        purchaseCurrency: 'SEK',
      ),
    );
    await tester.enterText(price, '10');
    await tester.pumpAndSettle();
    expect(session.working.saleCurrency, 'USD');
  });

  testWidgets('picking a buddy links the buyer, and clearing keeps the '
      'seller', (tester) async {
    final session = await pumpEditor(
      tester,
      sold.copyWith(
        sellerBuddyId: 'b1',
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: 'g1',
            key: 'retailer',
            valueText: 'Anna Berg',
          ),
        ],
      ),
    );
    await tester.enterText(buyer, 'ann');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buddy'));
    await tester.pumpAndSettle();
    expect(buyerChip, findsOneWidget);
    expect(session.working.buyerBuddyId, 'b1');
    expect(session.working.buyer, 'Anna Berg');

    await tester.tap(find.byTooltip('Clear buyer'));
    await tester.pumpAndSettle();
    expect(session.working.buyerBuddyId, isNull);
    expect(session.working.buyer, isNull);
    expect(session.working.sellerBuddyId, 'b1');
    expect(session.working.retailer, 'Anna Berg');
  });

  testWidgets('a long buyer and a large price fit a narrow phone', (
    tester,
  ) async {
    await pumpEditor(
      tester,
      sold.copyWith(
        salePrice: 12345678.99,
        saleCurrency: 'IDR',
        buyerBuddyId: 'b9',
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: 'g1',
            key: 'buyer',
            valueText: 'Maximiliana Oberhuber-Schwarzenbacher of the Lake Club',
          ),
        ],
      ),
      size: const Size(320, 3200),
    );
    expect(buyerChip, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('a stored sale opens unchanged', () {
    final session = EditSession(
      sold.copyWith(salePrice: 250, saleCurrency: 'SEK'),
    );
    addTearDown(session.dispose);
    session.set(gearSalePriceField, (price: 250.0, currency: 'SEK'));
    expect(session.isDirty, isFalse);
    session.set(gearSalePriceField, (price: null, currency: 'SEK'));
    expect(session.working.salePrice, isNull);
    expect(session.working.saleCurrency, isNull);
  });

  testWidgets('a three-letter currency code fits the narrowest phone', (
    tester,
  ) async {
    await pumpEditor(
      tester,
      sold.copyWith(salePrice: 12345678.99, saleCurrency: 'NOK'),
      size: const Size(320, 2600),
    );
    // Its box: the field less its arrow and padding, against the text's own
    // width.
    final field = find.descendant(
      of: currency,
      matching: find.byType(EditableText),
    );
    final text = tester.state<EditableTextState>(field).renderEditable;
    expect(text.maxScrollExtent, 0);
    expect(tester.takeException(), isNull);
  });
}
