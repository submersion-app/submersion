import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_options.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// The Sites layer's options with step 2's pickers (issue #5896).
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  Future<ProviderContainer> pumpOptions(
    WidgetTester tester, {
    SiteMapSizeBy size = SiteMapSizeBy.dives,
    SiteMapColorBy color = const SiteMapColorNone(),
    List<({String id, String name, int dives})> gear = const [
      (id: 'g1', name: 'Fins', dives: 3),
    ],
    List<({String key, int dives})> fields = const [(key: 'Boat', dives: 2)],
    List<String> currencies = const ['USD'],
    bool hasMoney = true,
  }) async {
    // Tall enough for the whole Color by menu.
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          siteMapSizeByProvider.overrideWith((ref) => size),
          siteMapColorByProvider.overrideWith((ref) => color),
          siteMapGearItemsProvider.overrideWith((ref) async => gear),
          siteMapCustomFieldKeysProvider.overrideWith((ref) async => fields),
          siteMapCurrenciesProvider.overrideWith((ref) async => currencies),
          siteMapHasMoneyProvider.overrideWith((ref) async => hasMoney),
        ],
        child: const Scaffold(body: SitesOptions()),
      ),
    );
    await tester.pump();
    await tester.pump();
    return ProviderScope.containerOf(tester.element(find.byType(SitesOptions)));
  }

  List<DropdownMenuItem<SiteMapColorBy>> colorItems(WidgetTester tester) =>
      tester
          .widget<DropdownButton<SiteMapColorBy>>(
            find.byKey(const ValueKey('insights_map_colorBy')),
          )
          .items!;

  List<DropdownMenuItem<SiteMapSizeBy>> sizeItems(WidgetTester tester) => tester
      .widget<DropdownButton<SiteMapSizeBy>>(
        find.byKey(const ValueKey('insights_map_sizeBy')),
      )
      .items!;

  DropdownMenuItem<SiteMapColorBy> colorItem(
    WidgetTester tester,
    SiteMapColorBy value,
  ) => colorItems(tester).singleWhere((i) => i.value == value);

  testWidgets('the options decide the money choices without reading money', (
    tester,
  ) async {
    final c = await pumpOptions(tester);
    expect(c.exists(siteMapCurrenciesProvider), isFalse);
    expect(c.exists(siteMapMoneyByCurrencyProvider), isFalse);
  });

  testWidgets('the lists hold the new choices', (tester) async {
    await pumpOptions(tester);
    expect(sizeItems(tester), hasLength(5));
    expect(
      colorItems(tester).where((i) => i.value is SiteMapColorMeasure),
      hasLength(10),
    );
    expect(
      colorItems(tester).where((i) => i.value is SiteMapColorCategory),
      hasLength(10),
    );
  });

  testWidgets('the field row appears for custom field', (tester) async {
    final c = await pumpOptions(tester);
    expect(find.byKey(const ValueKey('insights_map_fieldKey')), findsNothing);
    c.read(siteMapColorByProvider.notifier).state = const SiteMapColorCategory(
      SiteMapCategory.customField,
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('insights_map_fieldKey')), findsOneWidget);
    expect(find.text('Boat'), findsOneWidget);
  });

  testWidgets('the item row appears for gear used', (tester) async {
    await pumpOptions(
      tester,
      color: const SiteMapColorMeasure(SiteMapMeasure.gearShare),
    );
    expect(find.byKey(const ValueKey('insights_map_gearItem')), findsOneWidget);
    expect(find.text('Fins'), findsOneWidget);
  });

  testWidgets('the currency row appears only with two currencies', (
    tester,
  ) async {
    final c = await pumpOptions(tester, currencies: const ['EUR', 'USD']);
    // No money choice: no currency row.
    expect(find.byKey(const ValueKey('insights_map_currency')), findsNothing);

    c.read(siteMapColorByProvider.notifier).state = const SiteMapColorMeasure(
      SiteMapMeasure.spentPerDive,
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('insights_map_currency')), findsOneWidget);
  });

  testWidgets('one currency needs no currency row', (tester) async {
    await pumpOptions(tester, size: SiteMapSizeBy.money);
    expect(find.byKey(const ValueKey('insights_map_currency')), findsNothing);
  });

  testWidgets('empty pickers show the choice disabled with a reason', (
    tester,
  ) async {
    await pumpOptions(
      tester,
      gear: const [],
      fields: const [],
      currencies: const [],
      hasMoney: false,
    );
    final gearUsed = colorItem(
      tester,
      const SiteMapColorMeasure(SiteMapMeasure.gearShare),
    );
    final field = colorItem(
      tester,
      const SiteMapColorCategory(SiteMapCategory.customField),
    );
    final spent = colorItem(
      tester,
      const SiteMapColorMeasure(SiteMapMeasure.spentPerDive),
    );
    final money = sizeItems(
      tester,
    ).singleWhere((i) => i.value == SiteMapSizeBy.money);
    expect(gearUsed.enabled, isFalse);
    expect(field.enabled, isFalse);
    expect(spent.enabled, isFalse);
    expect(money.enabled, isFalse);
    expect(
      colorItem(
        tester,
        const SiteMapColorMeasure(SiteMapMeasure.species),
      ).enabled,
      isTrue,
    );

    // The reasons, read off the menu.
    await tester.tap(find.byKey(const ValueKey('insights_map_colorBy')));
    await tester.pumpAndSettle();
    expect(find.text('No gear logged'), findsOneWidget);
    expect(find.text('No custom fields logged'), findsOneWidget);
    expect(find.text('No costs logged'), findsOneWidget);
  });

  testWidgets('picking another gear item, field or currency records it', (
    tester,
  ) async {
    final c = await pumpOptions(
      tester,
      color: const SiteMapColorMeasure(SiteMapMeasure.gearShare),
      gear: const [
        (id: 'g1', name: 'Fins', dives: 3),
        (id: 'g2', name: 'Mask', dives: 2),
      ],
      fields: const [(key: 'Boat', dives: 2), (key: 'Guide', dives: 1)],
      currencies: const ['EUR', 'USD'],
    );
    Future<void> pick(String key, String option) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    await pick('insights_map_gearItem', 'Mask');
    expect(c.read(siteMapGearItemChoiceProvider), 'g2');

    c.read(siteMapColorByProvider.notifier).state = const SiteMapColorCategory(
      SiteMapCategory.customField,
    );
    await tester.pumpAndSettle();
    await pick('insights_map_fieldKey', 'Guide');
    expect(c.read(siteMapCustomFieldKeyChoiceProvider), 'Guide');

    c.read(siteMapSizeByProvider.notifier).state = SiteMapSizeBy.money;
    await tester.pumpAndSettle();
    await pick('insights_map_currency', 'USD');
    expect(c.read(siteMapCurrencyChoiceProvider), 'USD');
  });
}
