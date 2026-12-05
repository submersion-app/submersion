import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'catalogue_browser_test_kit.dart';

void main() {
  final a = catalogueLight(
    'a',
    'Bigblue',
    'AL1200NP',
    attributes: {'lumens': 1200, 'depth_rating_m': 100},
  );
  final b = catalogueLight(
    'b',
    'Kraken Sports',
    'Hydra 1500',
    attributes: {'lumens': 1500, 'burn_time_h': 2},
  );
  final c = catalogueLight(
    'c',
    'Mares',
    'EOS 20RZ',
    attributes: {'lumens': 2300},
  );
  final d = catalogueLight(
    'd',
    'OrcaTorch',
    'D710',
    attributes: {'lumens': 3000},
  );
  final catalogue = catalogueOf([a, b, c, d]);

  String compare(String ids) => '/equipment/catalogue/compare?ids=$ids';

  testWidgets('a row per spec any model has, Not listed where one lacks it', (
    tester,
  ) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: compare('a,b'),
      size: const Size(1200, 900),
    );
    expect(find.text('Bigblue AL1200NP'), findsOneWidget);
    expect(find.text('Kraken Sports Hydra 1500'), findsOneWidget);
    expect(find.byKey(const ValueKey('compare-row-lumens')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('compare-row-burn_time_h')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('compare-row-depth_rating_m')),
      findsOneWidget,
    );
    // A burn time and a depth rating each one model lacks, and neither
    // has maker's pages.
    expect(find.text('Not listed'), findsNWidgets(4));
  });

  testWidgets('no value is marked better than another', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: compare('a,b'),
      size: const Size(1200, 900),
    );
    final styles = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('compare-row-lumens')),
            matching: find.byType(Text),
          ),
        )
        .skip(1)
        .map((t) => t.style)
        .toSet();
    expect(styles.length, 1);
  });

  testWidgets('four models fit a phone by scrolling sideways', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: compare('a,b,c,d'),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Bigblue AL1200NP'), findsOneWidget);
  });

  testWidgets('drops ids this device lacks', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: compare('a,gone,b'),
      size: const Size(1200, 900),
    );
    expect(find.text('Bigblue AL1200NP'), findsOneWidget);
    expect(find.text('Kraken Sports Hydra 1500'), findsOneWidget);
  });

  testWidgets('says so with fewer than two known models', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: compare('a,gone'),
    );
    expect(find.text('Choose at least two models to compare.'), findsOneWidget);
  });

  testWidgets('removing a model drops its column', (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: compare('a,b,c'),
      size: const Size(1200, 900),
    );
    await tester.tap(find.byKey(const ValueKey('compare-remove-c')));
    await tester.pumpAndSettle();
    expect(find.text('Mares EOS 20RZ'), findsNothing);
    expect(find.text('Bigblue AL1200NP'), findsOneWidget);
  });

  testWidgets("a model's name opens its page", (tester) async {
    await pumpCatalogueRoute(
      tester,
      catalogue: catalogue,
      location: compare('a,b'),
      size: const Size(1200, 900),
    );
    await tester.tap(find.text('Kraken Sports Hydra 1500'));
    await tester.pumpAndSettle();
    expect(find.text('Hydra 1500'), findsWidgets);
    expect(find.text('Add to my gear'), findsOneWidget);
  });
}
