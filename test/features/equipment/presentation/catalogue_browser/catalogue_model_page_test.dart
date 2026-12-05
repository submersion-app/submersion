import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_model_page.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import 'catalogue_browser_test_kit.dart';

void main() {
  final al1200 = EquipmentCatalogueRecord(
    id: 'bigblue-al1200np',
    manufacturer: 'Bigblue',
    manufacturerAliases: const ['Big Blue'],
    model: 'AL1200NP',
    aliases: const ['AL 1200 NP'],
    type: EquipmentType.light,
    attributes: const {'lumens': 1200, 'depth_rating_m': 100},
    links: const EquipmentCatalogueLinks(product: 'https://bigblue.example/p'),
    sources: [
      EquipmentCatalogueSource(
        url: 'https://bigblue.example/p',
        publisher: CataloguePublisher.manufacturer,
        checked: DateTime.utc(2026, 11, 27),
        fields: const {'attributes.lumens', 'links.product'},
      ),
    ],
  );
  final close = catalogueLight(
    'kraken-hydra',
    'Kraken Sports',
    'Hydra 1500',
    attributes: {'lumens': 1500},
  );
  final bare = catalogueLight('aqua-zeta', 'Aqua Lung', 'Zeta');
  final catalogue = catalogueOf([al1200, close, bare]);
  const page = '/equipment/catalogue/bigblue-al1200np';

  testWidgets('shows the specs, other names, links and sources', (
    tester,
  ) async {
    await pumpCatalogueRoute(tester, catalogue: catalogue, location: page);
    expect(find.text('AL1200NP'), findsWidgets);
    expect(find.text('Lumens'), findsWidgets);
    expect(find.text('1200'), findsOneWidget);
    expect(find.text('100 m'), findsOneWidget);
    expect(find.text('AL 1200 NP, Big Blue'), findsOneWidget);
    expect(find.text('Product page'), findsOneWidget);
    expect(
      find.text('From the manufacturer, checked Nov 27, 2026'),
      findsOneWidget,
    );
  });

  testWidgets('no maker\'s pages heading when no link opens (code review)', (
    tester,
  ) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogueOf([
        al1200.copyWith(
          links: const EquipmentCatalogueLinks(product: 'see the box'),
        ),
      ]),
      location: page,
    );
    expect(find.text("Maker's pages"), findsNothing);
  });

  testWidgets('a catalogue with no copy read says so (Copilot)', (
    tester,
  ) async {
    // The provider hands back an empty catalogue when neither copy reads.
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogueOf(const []),
      location: page,
    );
    expect(
      find.text("The equipment catalogue isn't available on this device."),
      findsOneWidget,
    );
  });

  testWidgets('a catalogue that cannot be read says so (code review)', (
    tester,
  ) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: page,
      catalogueOverride: equipmentCatalogueProvider.overrideWith(
        (ref) async => throw StateError('unreadable'),
      ),
    );
    expect(
      find.text("The equipment catalogue isn't available on this device."),
      findsOneWidget,
    );
    expect(
      find.text("This model isn't in the catalogue on this device."),
      findsNothing,
    );
  });

  testWidgets('a depth follows the diver units', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: page,
      settings: const AppSettings(depthUnit: DepthUnit.feet),
    );
    expect(find.text('328.1 ft'), findsOneWidget);
  });

  testWidgets('a model with no specs says so', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: '/equipment/catalogue/aqua-zeta',
    );
    expect(
      find.text('The catalogue has no specs for this model yet.'),
      findsOneWidget,
    );
    // The way to add one sits beside the message (code review).
    await tester.tap(find.byKey(const ValueKey('catalogue-specs-suggest')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('correction-field')), findsOneWidget);
  });

  testWidgets('lists the closest models of its type', (tester) async {
    await pumpCatalogueRoute(tester, catalogue: catalogue, location: page);
    await tester.scrollUntilVisible(find.text('Similar models'), 300);
    expect(find.text('Kraken Sports Hydra 1500'), findsOneWidget);
    // Shares no spec: never listed as similar.
    expect(find.text('Aqua Lung Zeta'), findsNothing);
  });

  testWidgets('hides similar models when none share a spec', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: '/equipment/catalogue/aqua-zeta',
    );
    expect(find.text('Similar models'), findsNothing);
  });

  testWidgets('one item in your gear is named, and opens', (tester) async {
    final harness = await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: page,
      gear: const {
        'bigblue-al1200np': [
          EquipmentItem(id: 'e1', name: 'Primary', type: EquipmentType.light),
        ],
      },
    );
    expect(find.text('In your gear: Primary'), findsOneWidget);
    await tester.tap(find.text('In your gear: Primary'));
    await tester.pumpAndSettle();
    expect(harness.pushed, ['/equipment/e1']);
  });

  testWidgets('several items are counted, with a status that is not active', (
    tester,
  ) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: page,
      gear: const {
        'bigblue-al1200np': [
          EquipmentItem(id: 'e1', name: 'Primary', type: EquipmentType.light),
          EquipmentItem(
            id: 'e2',
            name: 'Old light',
            type: EquipmentType.light,
            status: EquipmentStatus.sold,
          ),
        ],
      },
    );
    expect(find.text('2 items in your gear'), findsOneWidget);
    expect(find.text('Old light · Sold'), findsOneWidget);
  });

  testWidgets('Add to wanted starts a wanted item of the model', (
    tester,
  ) async {
    final harness = await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: page,
    );
    await tester.scrollUntilVisible(find.text('Add to wanted'), 300);
    await tester.tap(find.text('Add to wanted'));
    await tester.pumpAndSettle();
    expect(harness.pushed, [
      '/equipment/new?type=light&catalogue=bigblue-al1200np&status=wanted',
    ]);
  });

  testWidgets('Add to my gear starts an item of the model', (tester) async {
    final harness = await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: page,
    );
    await tester.scrollUntilVisible(find.text('Add to my gear'), 300);
    await tester.tap(find.text('Add to my gear'));
    await tester.pumpAndSettle();
    expect(harness.pushed, [
      '/equipment/new?type=light&catalogue=bigblue-al1200np',
    ]);
  });

  testWidgets('an id this device lacks says so', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: '/equipment/catalogue/gone-model',
    );
    expect(
      find.text("This model isn't in the catalogue on this device."),
      findsOneWidget,
    );
  });

  testWidgets('in pick mode the page offers Use this model only', (
    tester,
  ) async {
    EquipmentCatalogueRecord? picked;
    await pumpCatalogueWidget(
      tester,
      catalogue: catalogue,
      child: CatalogueModelPage(
        recordId: 'bigblue-al1200np',
        onPick: (record) => picked = record,
      ),
    );
    expect(find.text('Add to my gear'), findsNothing);
    expect(find.text('Add to wanted'), findsNothing);
    await tester.scrollUntilVisible(find.text('Use this model'), 300);
    await tester.tap(find.text('Use this model'));
    expect(picked, al1200);
  });

  testWidgets('in pick mode an unknown model steps back, keeping the editor '
      '(final review)', (tester) async {
    await pumpCatalogueWidget(
      tester,
      catalogue: catalogue,
      child: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    CatalogueModelPage(recordId: 'gone', onPick: (_) {}),
              ),
            ),
            child: const Text('EDITOR'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('EDITOR'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Browse the catalogue'));
    await tester.pumpAndSettle();
    expect(find.text('EDITOR'), findsOneWidget);
  });

  testWidgets('in pick mode your own items do not open', (tester) async {
    await pumpCatalogueWidget(
      tester,
      catalogue: catalogue,
      gear: const {
        'bigblue-al1200np': [
          EquipmentItem(id: 'e1', name: 'Primary', type: EquipmentType.light),
        ],
      },
      child: CatalogueModelPage(recordId: 'bigblue-al1200np', onPick: (_) {}),
    );
    await tester.tap(find.text('In your gear: Primary'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(CatalogueModelPage), findsOneWidget);
  });

  testWidgets('an undated source says who gives what', (tester) async {
    final undated = catalogueOf([
      const EquipmentCatalogueRecord(
        id: 'old',
        manufacturer: 'Mares',
        model: 'Old',
        type: EquipmentType.light,
        attributes: {'lumens': 300},
        sources: [
          EquipmentCatalogueSource(
            publisher: CataloguePublisher.thirdParty,
            fields: {'manufacturer', 'model', 'equipmentType', 'links.manual'},
          ),
        ],
      ),
    ]);
    await pumpCatalogueRoute(
      tester,
      catalogue: undated,
      location: '/equipment/catalogue/old',
    );
    expect(find.text('From a third party'), findsOneWidget);
    expect(find.textContaining('Gives '), findsOneWidget);
    expect(find.textContaining('Manual'), findsWidgets);
  });

  testWidgets('in pick mode a similar model opens with Use this model', (
    tester,
  ) async {
    EquipmentCatalogueRecord? picked;
    await pumpCatalogueWidget(
      tester,
      catalogue: catalogue,
      child: CatalogueModelPage(
        recordId: 'bigblue-al1200np',
        onPick: (record) => picked = record,
      ),
    );
    await tester.scrollUntilVisible(find.text('Kraken Sports Hydra 1500'), 300);
    await tester.tap(find.text('Kraken Sports Hydra 1500'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Use this model'), 300);
    await tester.tap(find.text('Use this model'));
    expect(picked, close);
  });

  testWidgets('a long name fits a phone', (tester) async {
    final long = catalogueOf([
      catalogueLight(
        'long',
        'Extraordinarily Long Maker Name Industries',
        'Ultra Wide Beam Primary Canister Light Pro Max 9000 Edition',
      ),
    ]);
    await pumpCatalogueRoute(
      tester,
      catalogue: long,
      location: '/equipment/catalogue/long',
    );
    expect(tester.takeException(), isNull);
  });
}
