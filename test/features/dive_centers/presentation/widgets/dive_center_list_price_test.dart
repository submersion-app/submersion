import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/services/dive_center_price_sort.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/compact_dive_center_list_tile.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_list_content.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';

DiveCenter _center(String id, String name) => DiveCenter(
  id: id,
  name: name,
  city: 'Dahab',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

CenterListPrice _single(double amount, String currency) =>
    CenterListPrice(perDive: amount, currency: currency);

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child,
    List<Object> extra,
  ) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [...overrides, ...extra].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the detailed tile shows the single-dive price', (tester) async {
    final center = _center('c1', 'Blue Ocean');
    await pump(tester, DiveCenterListTile(center: center), [
      diveCenterDiveCountProvider('c1').overrideWith((ref) async => 3),
      centerListPricesProvider.overrideWith(
        (ref) async => {'c1': _single(45, 'EUR')},
      ),
    ]);
    expect(find.text('€45.00 a dive'), findsOneWidget);
  });

  testWidgets('a centre with only packages shows its rate from them '
      '(issue #5671)', (tester) async {
    final center = _center('c1', 'Blue Marlin');
    await pump(tester, DiveCenterListTile(center: center), [
      diveCenterDiveCountProvider('c1').overrideWith((ref) async => 2),
      centerListPricesProvider.overrideWith(
        (ref) async => {
          'c1': const CenterListPrice(
            perDive: 35,
            currency: 'EUR',
            fromPackage: true,
          ),
        },
      ),
    ]);
    expect(find.text('from €35.00 a dive'), findsOneWidget);
  });

  testWidgets('a tile without a price shows none', (tester) async {
    final center = _center('c1', 'Blue Ocean');
    await pump(tester, DiveCenterListTile(center: center), [
      diveCenterDiveCountProvider('c1').overrideWith((ref) async => 3),
      centerListPricesProvider.overrideWith((ref) async => {}),
    ]);
    expect(find.textContaining('a dive'), findsNothing);
  });

  testWidgets('the detailed tile keeps its rating, affiliations and count '
      'spinner beside a price', (tester) async {
    final center = DiveCenter(
      id: 'c1',
      name: 'Blue Marlin',
      city: 'Gozo',
      rating: 4.5,
      affiliations: const ['PADI', 'SSI'],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          // The count never arrives, so the tile shows its spinner.
          diveCenterDiveCountProvider(
            'c1',
          ).overrideWith((ref) => Completer<int>().future),
          centerListPricesProvider.overrideWith(
            (ref) async => {'c1': _single(45, 'EUR')},
          ),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: DiveCenterListTile(center: center)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('€45.00 a dive'), findsOneWidget);
    expect(find.text('PADI, SSI'), findsOneWidget);
    expect(find.byIcon(Icons.star), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('the compact tile shows the price beside the place', (
    tester,
  ) async {
    await pump(
      tester,
      CompactDiveCenterListTile(
        center: _center('c1', 'Blue Ocean'),
        diveCount: 3,
        priceLabel: '€45.00 a dive',
      ),
      const [],
    );
    expect(find.text('€45.00 a dive'), findsOneWidget);
    expect(find.text('Dahab'), findsOneWidget);
  });

  test('sorting by price per dive groups currencies, none last', () {
    final centers = [
      _center('none', 'No price'),
      _center('thb', 'Koh Tao'),
      _center('eur45', 'Reef'),
      _center('eur40', 'Blue'),
      _center('pkg35', 'Packages only'),
    ];
    final prices = {
      'thb': _single(1500, 'THB'),
      'eur45': _single(45, 'EUR'),
      'eur40': _single(40, 'EUR'),
      'pkg35': const CenterListPrice(
        perDive: 35,
        currency: 'EUR',
        fromPackage: true,
      ),
    };
    List<String> sorted(SortDirection direction) => applyDiveCenterSorting(
      centers,
      SortState(
        field: DiveCenterSortField.singleDivePrice,
        direction: direction,
      ),
      const {},
      listPrices: prices,
      defaultCurrency: 'EUR',
    ).map((c) => c.id).toList();
    expect(sorted(SortDirection.ascending), [
      'pkg35',
      'eur40',
      'eur45',
      'thb',
      'none',
    ]);
    expect(sorted(SortDirection.descending), [
      'eur45',
      'eur40',
      'pkg35',
      'thb',
      'none',
    ]);
  });

  test('sorting descending turns prices whose codes differ only in case', () {
    final centers = [_center('a', 'A'), _center('b', 'B')];
    final prices = {'a': _single(40, 'eur'), 'b': _single(45, 'EUR')};
    final sorted = applyDiveCenterSorting(
      centers,
      const SortState(
        field: DiveCenterSortField.singleDivePrice,
        direction: SortDirection.descending,
      ),
      const {},
      listPrices: prices,
      defaultCurrency: 'EUR',
    ).map((c) => c.id).toList();
    expect(sorted, ['b', 'a']);
  });

  group('centerListPriceLabel', () {
    final l10n = AppLocalizationsEn();

    test('a single dive reads as a price a dive', () {
      expect(
        centerListPriceLabel(l10n, _single(45, 'EUR'), 'USD'),
        '€45.00 a dive',
      );
    });

    test('a package rate reads as from, in the default currency when it '
        'has none', () {
      expect(
        centerListPriceLabel(
          l10n,
          const CenterListPrice(perDive: 35, fromPackage: true),
          'EUR',
        ),
        'from €35.00 a dive',
      );
    });

    test('no price gives no label', () {
      expect(centerListPriceLabel(l10n, null, 'EUR'), isNull);
    });
  });

  testWidgets('a long price label fits a phone-width compact row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      CompactDiveCenterListTile(
        center: _center('c1', 'Blue Marlin Dive Centre'),
        diveCount: 2,
        priceLabel: 'a partir de R\$ 1.500,00 por mergulho',
      ),
      const [],
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long price label fits a phone-width detailed card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      DiveCenterListTile(center: _center('c1', 'Blue Marlin')),
      [
        diveCenterDiveCountProvider('c1').overrideWith((ref) async => 2),
        centerListPricesProvider.overrideWith(
          (ref) async => {
            'c1': const CenterListPrice(
              perDive: 1500,
              currency: 'BRL',
              fromPackage: true,
            ),
          },
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Blue Marlin'), findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byKey(const ValueKey('center-price-c1')),
    );
    expect(paragraph.maxLines, isNull);
    // On a 360-wide phone the label takes at most its share of the row, so
    // the name keeps the rest (issue #5671).
    expect(
      tester.getSize(find.byKey(const ValueKey('center-price-c1'))).width,
      lessThan(kListPriceLabelMaxWidth),
    );
  });

  testWidgets('with large text the compact price wraps in full rather than '
      'losing its amount', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const label = 'a partir de R\$ 1.500,00 por mergulho';
    await pump(
      tester,
      MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 800),
          textScaler: TextScaler.linear(3),
        ),
        // In a scroll view, as in the list, where a row may grow as tall
        // as its wrapped label needs.
        child: SingleChildScrollView(
          child: CompactDiveCenterListTile(
            center: _center('c1', 'Blue Marlin'),
            diveCount: 2,
            priceLabel: label,
          ),
        ),
      ),
      const [],
    );
    expect(tester.takeException(), isNull);
    final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
    expect(paragraph.maxLines, isNull);
  });

  // At 2x, Android's largest font scale: the test font draws every glyph a
  // full em wide, so at 3x the dive count alone outgrows a 360-wide card.
  testWidgets('with large text the detailed card price wraps in full', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 1200),
          textScaler: TextScaler.linear(2),
        ),
        child: SingleChildScrollView(
          child: DiveCenterListTile(center: _center('c1', 'Blue Marlin')),
        ),
      ),
      [
        diveCenterDiveCountProvider('c1').overrideWith((ref) async => 2),
        centerListPricesProvider.overrideWith(
          (ref) async => {
            'c1': const CenterListPrice(
              perDive: 1500,
              currency: 'BRL',
              fromPackage: true,
            ),
          },
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byKey(const ValueKey('center-price-c1')),
    );
    expect(paragraph.maxLines, isNull);
  });

  test('the price label cap is a share of a narrow row, and the full cap '
      'on a wide one', () {
    expect(
      listPriceLabelMaxWidth(300),
      closeTo(300 * kListPriceLabelMaxShare, 1e-9),
    );
    expect(listPriceLabelMaxWidth(1200), kListPriceLabelMaxWidth);
    expect(listPriceLabelMaxWidth(double.infinity), kListPriceLabelMaxWidth);
  });
}
