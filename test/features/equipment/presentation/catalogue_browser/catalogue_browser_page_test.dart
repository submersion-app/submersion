import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_page.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/core/providers/provider.dart';

import 'catalogue_browser_test_kit.dart';

Finder _row(String id) => find.byKey(ValueKey('catalogue-row-$id'));
Finder _tick(String id) => find.byKey(ValueKey('catalogue-tick-$id'));
final _compare = find.byKey(const ValueKey('catalogue-compare'));
const _lights = '/equipment/catalogue?type=light';

Future<void> _pickType(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const ValueKey('catalogue-type')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  final lights = [
    catalogueLight(
      'bigblue-al1200np',
      'Bigblue',
      'AL1200NP',
      attributes: {'lumens': 1200, 'burn_time_h': 2.5},
    ),
    catalogueLight('kraken-hydra', 'Kraken Sports', 'Hydra 1500'),
    catalogueLight('mares-eos', 'Mares', 'EOS 20RZ'),
    catalogueLight('scubapro-nova', 'Scubapro', 'Nova 850'),
    catalogueLight('orca-d710', 'OrcaTorch', 'D710'),
  ];
  const suits = [
    EquipmentCatalogueRecord(
      id: 'bare-velocity',
      manufacturer: 'BARE',
      model: 'Velocity 7mm',
      type: EquipmentType.wetsuit,
    ),
    EquipmentCatalogueRecord(
      id: 'bare-reactive',
      manufacturer: 'BARE',
      model: 'Reactive 5mm',
      type: EquipmentType.wetsuit,
    ),
  ];
  final catalogue = catalogueOf([...lights, ...suits]);

  testWidgets('the type list holds only types with records, with counts', (
    tester,
  ) async {
    await pumpCatalogueRoute(tester, catalogue: catalogue, location: _lights);
    await tester.tap(find.byKey(const ValueKey('catalogue-type')));
    await tester.pumpAndSettle();
    expect(find.text('Light (5)'), findsWidgets);
    expect(find.text('Wetsuit (2)'), findsWidgets);
    expect(find.textContaining('BCD'), findsNothing);
  });

  testWidgets('opens on the type in the address', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: '/equipment/catalogue?type=wetsuit',
    );
    expect(_row('bare-velocity'), findsOneWidget);
    expect(_row('bigblue-al1200np'), findsNothing);
    expect(find.text('2 models · catalogue of Nov 30, 2026'), findsOneWidget);
  });

  testWidgets('the address carries words as q and a maker in any case '
      '(final review)', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: '/equipment/catalogue?type=light&maker=kraken%20sports&q=hydra',
    );
    expect(find.text('Kraken Sports'), findsWidgets);
    expect(_row('kraken-hydra'), findsOneWidget);
    expect(_row('mares-eos'), findsNothing);
  });

  testWidgets('a maker the catalogue lacks is dropped', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: '/equipment/catalogue?type=light&maker=nobody',
    );
    expect(_row('mares-eos'), findsOneWidget);
    expect(find.text('Any maker'), findsOneWidget);
  });

  testWidgets('the chosen row is filled on a wide window', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: _lights,
      size: const Size(1200, 900),
    );
    await tester.tap(_row('mares-eos'));
    await tester.pumpAndSettle();
    final tile = tester.widget<ListTile>(
      find.descendant(of: _row('mares-eos'), matching: find.byType(ListTile)),
    );
    expect(tile.selected, isTrue);
    expect(tile.selectedTileColor, isNotNull);
  });

  testWidgets('a row shows the maker, the model and its specs', (tester) async {
    await pumpCatalogueRoute(tester, catalogue: catalogue, location: _lights);
    expect(find.text('Bigblue AL1200NP'), findsOneWidget);
    expect(find.text('Lumens 1200 · Burn time 150 min'), findsOneWidget);
  });

  testWidgets('typing narrows the list', (tester) async {
    await pumpCatalogueRoute(tester, catalogue: catalogue, location: _lights);
    await tester.enterText(
      find.byKey(const ValueKey('catalogue-search')),
      'hydra',
    );
    await tester.pumpAndSettle();
    expect(_row('kraken-hydra'), findsOneWidget);
    expect(_row('mares-eos'), findsNothing);
  });

  testWidgets('no match offers to suggest a model', (tester) async {
    await pumpCatalogueRoute(tester, catalogue: catalogue, location: _lights);
    await tester.enterText(
      find.byKey(const ValueKey('catalogue-search')),
      'zzzz',
    );
    await tester.pumpAndSettle();
    expect(find.text('No models match in Light.'), findsOneWidget);
    expect(find.text('Suggest a model'), findsOneWidget);
  });

  testWidgets('the list ends with a way to suggest a missing model', (
    tester,
  ) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: '/equipment/catalogue?type=wetsuit',
    );
    expect(find.text("Can't find your model? Suggest it"), findsOneWidget);
  });

  testWidgets('Compare shows at two ticks and a fifth tick is refused', (
    tester,
  ) async {
    await pumpCatalogueRoute(tester, catalogue: catalogue, location: _lights);
    expect(_compare, findsNothing);
    await tester.tap(_tick('bigblue-al1200np'));
    await tester.pump();
    expect(_compare, findsNothing);
    await tester.tap(_tick('kraken-hydra'));
    await tester.pump();
    expect(find.text('Compare (2)'), findsOneWidget);
    await tester.tap(_tick('mares-eos'));
    await tester.tap(_tick('scubapro-nova'));
    await tester.pump();
    await tester.tap(_tick('orca-d710'));
    await tester.pump();
    expect(find.text('You can compare up to four models.'), findsOneWidget);
    expect(find.text('Compare (4)'), findsOneWidget);
  });

  testWidgets('changing type clears the ticks', (tester) async {
    await pumpCatalogueRoute(tester, catalogue: catalogue, location: _lights);
    await tester.tap(_tick('bigblue-al1200np'));
    await tester.tap(_tick('kraken-hydra'));
    await tester.pump();
    await _pickType(tester, 'Wetsuit (2)');
    expect(_compare, findsNothing);
    expect(_row('bare-velocity'), findsOneWidget);
  });

  testWidgets('a model in your gear is tagged', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: _lights,
      gear: const {
        'mares-eos': [
          EquipmentItem(id: 'e1', name: 'Torch', type: EquipmentType.light),
        ],
      },
    );
    expect(
      find.descendant(
        of: _row('mares-eos'),
        matching: find.text('In your gear'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: _row('bigblue-al1200np'),
        matching: find.text('In your gear'),
      ),
      findsNothing,
    );
  });

  testWidgets('a refreshed catalogue without the shown type moves to one it '
      'has (code review)', (tester) async {
    final copy = StateProvider<EquipmentCatalogue>((ref) => catalogue);
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: '/equipment/catalogue?type=wetsuit',
      catalogueOverride: equipmentCatalogueProvider.overrideWith(
        (ref) async => ref.watch(copy),
      ),
    );
    expect(_row('bare-velocity'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CatalogueBrowserPage)),
    );
    container.read(copy.notifier).state = catalogueOf(lights);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_row('bigblue-al1200np'), findsOneWidget);
  });

  testWidgets('a locked type the catalogue lacks stays, listing nothing '
      '(code review)', (tester) async {
    // An existing item picks within its own type only: never one of
    // another type, which would bring that type's specs to the item.
    await pumpCatalogueWidget(
      tester,
      catalogue: catalogueOf(lights),
      child: CatalogueBrowserPage(
        initialType: EquipmentType.wetsuit,
        typeLocked: true,
        onPick: (_) {},
      ),
    );
    expect(tester.takeException(), isNull);
    expect(_row('bigblue-al1200np'), findsNothing);
    expect(find.textContaining('No models match'), findsOneWidget);
  });

  testWidgets('a maker narrows the list, and Any maker widens it again', (
    tester,
  ) async {
    await pumpCatalogueRoute(tester, catalogue: catalogue, location: _lights);
    await tester.tap(find.byKey(const ValueKey('catalogue-maker-light')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mares').last);
    await tester.pumpAndSettle();
    expect(_row('mares-eos'), findsOneWidget);
    expect(_row('bigblue-al1200np'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('catalogue-maker-light')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Any maker').last);
    await tester.pumpAndSettle();
    expect(_row('bigblue-al1200np'), findsOneWidget);
  });

  testWidgets('sorts by a spec either way, and back to name', (tester) async {
    final sorted = catalogueOf([
      catalogueLight('low', 'Alpha', 'Low', attributes: {'lumens': 500}),
      catalogueLight('high', 'Zulu', 'High', attributes: {'lumens': 3000}),
    ]);
    double top(String id) => tester.getTopLeft(_row(id)).dy;
    await pumpCatalogueRoute(tester, catalogue: sorted, location: _lights);
    expect(top('low'), lessThan(top('high')));
    Future<void> choose(String label) async {
      await tester.tap(find.byKey(const ValueKey('catalogue-sort')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, label),
      );
      await tester.pumpAndSettle();
    }

    await choose('Lumens');
    expect(top('high'), lessThan(top('low')));
    await choose('Low to high');
    expect(top('low'), lessThan(top('high')));
    await choose('Name');
    expect(top('low'), lessThan(top('high')));
  });

  testWidgets("Can't find opens a suggestion with the type and maker", (
    tester,
  ) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: '$_lights&maker=Mares',
    );
    await tester.tap(find.text("Can't find your model? Suggest it"));
    await tester.pumpAndSettle();
    final maker = tester.widget<TextField>(
      find.byKey(const ValueKey('new-model-maker')),
    );
    expect(maker.controller!.text, 'Mares');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-model-maker')), findsNothing);
  });

  testWidgets('a long name fits a phone without overflow', (tester) async {
    final long = catalogueOf([
      catalogueLight(
        'long',
        'Extraordinarily Long Maker Name Industries',
        'Ultra Wide Beam Primary Canister Light Pro Max 9000',
      ),
    ]);
    await pumpCatalogueRoute(tester, catalogue: long);
    expect(tester.takeException(), isNull);
    expect(_row('long'), findsOneWidget);
  });

  testWidgets('a type with hundreds of models scrolls', (tester) async {
    final many = catalogueOf([
      for (var i = 0; i < 359; i++)
        EquipmentCatalogueRecord(
          id: 'c$i',
          manufacturer: 'Maker ${i % 40}',
          model: 'Model $i',
          type: EquipmentType.computer,
        ),
    ]);
    await pumpCatalogueRoute(tester, catalogue: many);
    expect(find.text('359 models · catalogue of Nov 30, 2026'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text("Can't find your model? Suggest it"),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('says so when the catalogue is not available', (tester) async {
    await pumpCatalogueRoute(tester, catalogue: EquipmentCatalogue.empty);
    expect(
      find.text("The equipment catalogue isn't available on this device."),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('catalogue-type')), findsNothing);
  });

  testWidgets('a wide window shows the chosen model beside the list', (
    tester,
  ) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: _lights,
      size: const Size(1200, 900),
    );
    expect(find.text('Choose a model to see its details.'), findsOneWidget);
    await tester.tap(_row('mares-eos'));
    await tester.pumpAndSettle();
    expect(find.byType(CatalogueBrowserPage), findsOneWidget);
    expect(find.text('EOS 20RZ'), findsWidgets);
  });

  group('typos (issue #5770)', () {
    const closest = 'No exact match. Closest models:';

    Future<void> search(WidgetTester tester, String words) async {
      await tester.enterText(
        find.byKey(const ValueKey('catalogue-search')),
        words,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a search that finds something shows no closest models', (
      tester,
    ) async {
      await pumpCatalogueRoute(tester, catalogue: catalogue, location: _lights);
      await search(tester, 'hydr');
      expect(_row('kraken-hydra'), findsOneWidget);
      expect(find.text(closest), findsNothing);
      expect(find.textContaining('1 model '), findsOneWidget);
    });

    testWidgets('a misspelled search lists the closest models', (tester) async {
      await pumpCatalogueRoute(tester, catalogue: catalogue, location: _lights);
      await search(tester, 'krakne hydra');
      expect(find.text(closest), findsOneWidget);
      expect(_row('kraken-hydra'), findsOneWidget);
      expect(_row('mares-eos'), findsNothing);
      expect(find.textContaining('0 models'), findsNothing);
      expect(find.textContaining('No models match'), findsNothing);
      expect(find.text("Can't find your model? Suggest it"), findsOneWidget);
    });

    testWidgets('the closest models fit a narrow phone with large text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpCatalogueRoute(
        tester,
        catalogue: catalogueOf([
          for (var i = 0; i < 40; i++)
            catalogueLight('l$i', 'Kraken Sports', 'Hydra $i with a long name'),
        ]),
        location: _lights,
        size: const Size(360, 780),
      );
      await search(tester, 'krakne');
      expect(tester.takeException(), isNull);
      expect(find.text(closest), findsOneWidget);
      expect(_row('l0'), findsOneWidget);
    });
  });
}
