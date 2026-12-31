import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_prices_sitting.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_frame.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../pages/dive_center_detail_page_unlock_harness.dart';

DiveCenterPrice _price(
  String id,
  PriceKind kind,
  double amount, {
  int? dives,
  String? label,
  int order = 0,
  String currency = 'EUR',
}) => DiveCenterPrice(
  id: id,
  diveCenterId: 'dc1',
  kind: kind,
  label: label,
  diveCount: dives,
  unit: kind.defaultUnit,
  amount: amount,
  currency: currency,
  sortOrder: order,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  final l = AppLocalizationsEn();

  List<Object> pricesOverride(List<DiveCenterPrice> prices) => [
    diveCenterPricesProvider('dc1').overrideWith((ref) async => prices),
  ];

  EditSession<DiveCenter> sessionOf(WidgetTester tester) =>
      RecordEditScope.maybeOf<DiveCenter>(
        tester.element(find.byType(RecordCardFrame<DiveCenter>).first),
      )!.session!;

  Future<void> openPrices(WidgetTester tester) async {
    final pencil = find.byTooltip(
      l.recordEdit_editCardTooltip(l.diveCenters_prices_sectionTitle),
    );
    await tester.ensureVisible(pencil);
    await tester.tap(pencil);
    await tester.pumpAndSettle();
  }

  testWidgets('locked with no prices, the card is left out', (tester) async {
    await pumpDiveCenterPage(tester, extraOverrides: pricesOverride(const []));
    expect(find.text(l.diveCenters_prices_sectionTitle), findsNothing);
  });

  testWidgets('prices show their amounts, units and per-dive price', (
    tester,
  ) async {
    await pumpDiveCenterPage(
      tester,
      center: reefDivers.copyWith(pricesAsOf: DateTime.utc(2026, 3, 1)),
      extraOverrides: pricesOverride([
        _price('a', PriceKind.singleDive, 45),
        _price('b', PriceKind.divePackage, 400, dives: 10, order: 1),
        _price('c', PriceKind.gearRental, 25, label: 'Full kit', order: 2),
      ]),
    );
    expect(find.text(l.diveCenters_prices_sectionTitle), findsOneWidget);
    expect(find.text('Single dive'), findsOneWidget);
    expect(find.text('€45.00 per dive'), findsOneWidget);
    expect(find.text('10-dive package'), findsOneWidget);
    expect(find.text('€400.00'), findsOneWidget);
    expect(find.text('€40.00 a dive'), findsOneWidget);
    expect(find.text('Full kit'), findsOneWidget);
    expect(find.text('€25.00 per day'), findsOneWidget);
    expect(find.text('as of Mar 2026'), findsOneWidget);
  });

  testWidgets('dollar prices in different currencies read apart (#5657)', (
    tester,
  ) async {
    // intl gives MXN the same bare "$" as USD, so a peso rental beside
    // dollar dives read as dollars too.
    await pumpDiveCenterPage(
      tester,
      extraOverrides: pricesOverride([
        _price('a', PriceKind.singleDive, 81.2, currency: 'USD'),
        _price(
          'b',
          PriceKind.gearRental,
          20,
          label: 'Full kit',
          currency: 'MXN',
          order: 1,
        ),
      ]),
    );
    expect(find.text(r'$81.20 per dive'), findsOneWidget);
    expect(find.text(r'MX$20.00 per day'), findsOneWidget);
  });

  testWidgets('a price added in the sitting is saved with the card', (
    tester,
  ) async {
    final harness = await pumpDiveCenterPage(
      tester,
      openUnlocked: true,
      extraOverrides: pricesOverride(const []),
    );
    harness.save.runHeld = false;
    diveCenterPriceList.loadNone(sessionOf(tester));
    await tester.pumpAndSettle();
    await openPrices(tester);

    final add = find.byKey(const ValueKey('prices_add'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('price-save')));
    await tester.pumpAndSettle();
    expect(find.text(l.diveCenters_prices_amountInvalid), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('price-amount')), '45');
    await tester.tap(find.byKey(const ValueKey('price-save')));
    await tester.pumpAndSettle();
    final held = diveCenterPriceList.current(sessionOf(tester))!;
    expect(held.single.amount, 45);
    expect(held.single.kind, PriceKind.singleDive);
    // A first price starts in the diver's default currency.
    expect(held.single.currency, 'USD');
    expect(find.text(r'$45.00 per dive'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('prices-checked-today')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.forms_save));
    await tester.pumpAndSettle();

    final saved = harness.save.calls.single;
    expect(saved.cards, contains('prices'));
    final now = DateTime.now();
    expect(saved.after.pricesAsOf, DateTime.utc(now.year, now.month, now.day));
  });

  testWidgets('a package needs its dive count', (tester) async {
    await pumpDiveCenterPage(
      tester,
      openUnlocked: true,
      extraOverrides: pricesOverride(const []),
    );
    diveCenterPriceList.loadNone(sessionOf(tester));
    await tester.pumpAndSettle();
    await openPrices(tester);
    final add = find.byKey(const ValueKey('prices_add'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    // A single dive is always per dive: no unit to pick.
    expect(find.byKey(const ValueKey('price-unit')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('price-kind')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dive package').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('price-amount')), '400');
    await tester.tap(find.byKey(const ValueKey('price-save')));
    await tester.pumpAndSettle();
    expect(find.text(l.diveCenters_prices_diveCountInvalid), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('price-dive-count')),
      '5000',
    );
    await tester.tap(find.byKey(const ValueKey('price-save')));
    await tester.pumpAndSettle();
    expect(
      find.text(l.diveCenters_prices_diveCountTooMany(1000)),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('price-dive-count')),
      '10',
    );
    await tester.tap(find.byKey(const ValueKey('price-save')));
    await tester.pumpAndSettle();
    final held = diveCenterPriceList.current(sessionOf(tester))!.single;
    expect(held.diveCount, 10);
    expect(held.unit, PriceUnit.each);
  });

  testWidgets('thirty prices lay out at phone width', (tester) async {
    await pumpDiveCenterPage(
      tester,
      size: const Size(375, 3200),
      extraOverrides: pricesOverride([
        for (var i = 0; i < 30; i++)
          _price(
            'p$i',
            PriceKind.custom,
            1000.0 + i,
            label: 'A long custom fee name for site number $i on the reef',
            order: i,
          ),
      ]),
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining('A long custom fee name'), findsNWidgets(30));
  });

  testWidgets('a price in the default currency keeps it when edited', (
    tester,
  ) async {
    await pumpDiveCenterPage(
      tester,
      openUnlocked: true,
      extraOverrides: pricesOverride(const []),
    );
    final session = sessionOf(tester);
    diveCenterPriceList.loadNone(session);
    // No currency is the diver's default (USD here); the last price on the
    // list is in another one.
    diveCenterPriceList.set(session, [
      _price('a', PriceKind.singleDive, 45).copyWith(currency: null),
      _price('b', PriceKind.parkFee, 300, order: 1).copyWith(currency: 'THB'),
    ]);
    await tester.pumpAndSettle();
    await openPrices(tester);

    final row = find.byKey(const ValueKey('price-row-a'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('price-currency')),
        matching: find.text('USD'),
      ),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const ValueKey('price-label')), 'Shore');
    await tester.tap(find.byKey(const ValueKey('price-save')));
    await tester.pumpAndSettle();

    final held = diveCenterPriceList.current(session)!.first;
    expect(held.label, 'Shore');
    expect(held.currency, isNull);
  });
}
