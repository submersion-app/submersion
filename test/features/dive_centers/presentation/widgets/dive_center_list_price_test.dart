import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_list_item.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_list_content.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

DiveCenter _center(String id, String name) => DiveCenter(
  id: id,
  name: name,
  city: 'Dahab',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

DiveCenterPrice _single(String center, double amount, String currency) =>
    DiveCenterPrice(
      id: 'p-$center',
      diveCenterId: center,
      kind: PriceKind.singleDive,
      unit: PriceUnit.perDive,
      amount: amount,
      currency: currency,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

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
    await pump(tester, DiveCenterListItem(center: center), [
      diveCenterDiveCountProvider('c1').overrideWith((ref) async => 3),
      singleDivePricesProvider.overrideWith(
        (ref) async => {'c1': _single('c1', 45, 'EUR')},
      ),
    ]);
    expect(find.text('€45.00 a dive'), findsOneWidget);
  });

  testWidgets('a tile without a price shows none', (tester) async {
    final center = _center('c1', 'Blue Ocean');
    await pump(tester, DiveCenterListItem(center: center), [
      diveCenterDiveCountProvider('c1').overrideWith((ref) async => 3),
      singleDivePricesProvider.overrideWith((ref) async => {}),
    ]);
    expect(find.textContaining('a dive'), findsNothing);
  });

  testWidgets('the compact tile shows the price beside the place', (
    tester,
  ) async {
    await pump(
      tester,
      DiveCenterListItem(
        center: _center('c1', 'Blue Ocean'),
        mode: ListViewMode.compact,
      ),
      [
        diveCenterDiveCountProvider('c1').overrideWith((ref) async => 3),
        singleDivePricesProvider.overrideWith(
          (ref) async => {'c1': _single('c1', 45, 'EUR')},
        ),
      ],
    );
    expect(find.text('€45.00 a dive'), findsOneWidget);
    expect(find.text('Dahab'), findsOneWidget);
  });

  test('sorting by single-dive price groups currencies, none last', () {
    final centers = [
      _center('none', 'No price'),
      _center('thb', 'Koh Tao'),
      _center('eur45', 'Reef'),
      _center('eur40', 'Blue'),
    ];
    final prices = {
      'thb': _single('thb', 1500, 'THB'),
      'eur45': _single('eur45', 45, 'EUR'),
      'eur40': _single('eur40', 40, 'EUR'),
    };
    List<String> sorted(SortDirection direction) => applyDiveCenterSorting(
      centers,
      SortState(
        field: DiveCenterSortField.singleDivePrice,
        direction: direction,
      ),
      const {},
      singleDivePrices: prices,
      defaultCurrency: 'EUR',
    ).map((c) => c.id).toList();
    expect(sorted(SortDirection.ascending), ['eur40', 'eur45', 'thb', 'none']);
    expect(sorted(SortDirection.descending), ['eur45', 'eur40', 'thb', 'none']);
  });
}
