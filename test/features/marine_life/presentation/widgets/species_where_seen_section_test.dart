import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/marine_life/domain/entities/species_map_pins.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_map_prefs_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_map_providers.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_map/gbif_occurrence_layer.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_where_seen_section.dart';

import 'species_map/species_map_harness.dart';

SpeciesSitePin _logged(String id, String name, int count, double lat) =>
    SpeciesSitePin(
      siteId: id,
      siteName: name,
      latitude: lat,
      longitude: 115,
      kind: SpeciesPinKind.logged,
      sightingCount: count,
    );

final _pins = [
  _logged('a', 'Batu Bolong', 1, -8.0),
  _logged('b', 'Manta Point', 6, -8.5),
  _logged('c', 'Crystal Bay', 2, -8.7),
  _logged('d', 'Toyapakeh', 1, -8.6),
  const SpeciesSitePin(
    siteId: 'e',
    siteName: 'Sakenan',
    latitude: -8.4,
    longitude: 115.3,
    kind: SpeciesPinKind.expected,
    sightingCount: 0,
  ),
];

Future<void> _pump(
  WidgetTester tester,
  List<SpeciesSitePin> pins, {
  bool publicOn = false,
  bool fail = false,
  TextScaler? textScaler,
}) async {
  await tester.pumpWidget(
    await speciesMapHarness(
      prefs: {kSpeciesMapPublicLayerKey: publicOn},
      overrides: [
        speciesMapSpeciesPinsProvider(
          'manta',
        ).overrideWith((ref) async => fail ? throw StateError('db') : pins),
      ],
      child: Builder(
        builder: (context) => MediaQuery(
          data: textScaler == null
              ? MediaQuery.of(context)
              : MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: const SingleChildScrollView(
            child: SpeciesWhereSeenSection(speciesId: 'manta'),
          ),
        ),
      ),
    ),
  );
  // Avoid pumpAndSettle: the tile layer animates indefinitely.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Android 14's nonlinear font scaling at 200%: body text doubles, while
/// sizes far above any text size are hardly enlarged.
class _NonLinearDouble extends TextScaler {
  const _NonLinearDouble();

  @override
  double scale(double fontSize) => fontSize < 100 ? fontSize * 2 : fontSize;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => 2;
}

void main() {
  testWidgets('nonlinear text scaling stacks the button too', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester, const [], textScaler: const _NonLinearDouble());

    expect(tester.takeException(), isNull);
    final text = tester.getRect(find.text('Not logged at a mapped site yet.'));
    final button = tester.getRect(find.text('Open full map'));
    expect(button.top, greaterThanOrEqualTo(text.bottom));
  });

  testWidgets('an ordinary phone keeps the button beside the sites', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester, const []);

    final text = tester.getRect(find.text('Not logged at a mapped site yet.'));
    final button = tester.getRect(find.text('Open full map'));
    expect(button.top, lessThan(text.bottom));
    expect(button.left, greaterThan(text.left));
  });

  testWidgets('a narrow phone at a large text size: the button goes below', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester, const []);

    expect(tester.takeException(), isNull);
    final text = tester.getRect(find.text('Not logged at a mapped site yet.'));
    final button = tester.getRect(find.text('Open full map'));
    expect(button.top, greaterThanOrEqualTo(text.bottom));
    expect(button.right, lessThanOrEqualTo(320));
  });

  testWidgets('a shorter map under a small title', (tester) async {
    await _pump(tester, _pins);
    expect(tester.getSize(find.byType(FlutterMap)).height, 120);
    final title = find.text('Where seen');
    expect(
      tester.getTopLeft(title).dy -
          tester.getTopLeft(find.byType(SpeciesWhereSeenSection)).dy,
      Spacing.s16,
    );
    expect(
      tester.widget<Text>(title).style?.fontSize,
      Theme.of(tester.element(title)).textTheme.titleSmall?.fontSize,
    );
  });

  testWidgets('a locked map and the top three sites by count', (tester) async {
    await _pump(tester, _pins);

    expect(find.text('Where seen'), findsOneWidget);
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.interactionOptions.flags, InteractiveFlag.none);
    expect(
      find.text('Manta Point (6), Crystal Bay (2), Batu Bolong (1)'),
      findsOneWidget,
    );
  });

  testWidgets('with no pins shows the empty line and the open button', (
    tester,
  ) async {
    await _pump(tester, const []);

    expect(find.byType(FlutterMap), findsNothing);
    expect(find.text('Not logged at a mapped site yet.'), findsOneWidget);
    expect(find.text('Open full map'), findsOneWidget);
  });

  testWidgets('open full map goes to the species map for this species', (
    tester,
  ) async {
    await _pump(tester, _pins);

    await tester.tap(find.text('Open full map'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('page:/species/map?species=manta'), findsOneWidget);
  });

  testWidgets('the link carries an id with URL characters intact', (
    tester,
  ) async {
    const id = 'a+b&c';
    await tester.pumpWidget(
      await speciesMapHarness(
        overrides: [
          speciesMapSpeciesPinsProvider(id).overrideWith((ref) async => _pins),
        ],
        child: const SingleChildScrollView(
          child: SpeciesWhereSeenSection(speciesId: id),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Open full map'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('query:{species: a+b&c}'), findsOneWidget);
  });

  testWidgets('never draws the public layer, even when it is on', (
    tester,
  ) async {
    await _pump(tester, _pins, publicOn: true);

    expect(find.byType(GbifOccurrenceLayer), findsNothing);
    expect(find.byType(TileLayer), findsOneWidget);
  });

  testWidgets('a failed read says so instead of "not logged"', (tester) async {
    await _pump(tester, const [], fail: true);

    expect(find.text('Could not load the species map.'), findsOneWidget);
    expect(find.text('Not logged at a mapped site yet.'), findsNothing);
  });

  testWidgets('says nothing about the species while its sites load', (
    tester,
  ) async {
    await tester.pumpWidget(
      await speciesMapHarness(
        overrides: [
          speciesMapSpeciesPinsProvider(
            'manta',
          ).overrideWith((ref) => Completer<List<SpeciesSitePin>>().future),
        ],
        child: const SingleChildScrollView(
          child: SpeciesWhereSeenSection(speciesId: 'manta'),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Not logged at a mapped site yet.'), findsNothing);
    expect(find.text('Open full map'), findsOneWidget);
  });

  testWidgets('re-frames the locked map when its sites change', (tester) async {
    final pins = StateProvider<List<SpeciesSitePin>>(
      (ref) => [_logged('a', 'Batu Bolong', 3, -8.0)],
    );
    await tester.pumpWidget(
      await speciesMapHarness(
        overrides: [
          speciesMapSpeciesPinsProvider(
            'manta',
          ).overrideWith((ref) async => ref.watch(pins)),
        ],
        child: const SingleChildScrollView(
          child: SpeciesWhereSeenSection(speciesId: 'manta'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      MapCamera.of(tester.element(find.byType(MarkerLayer))).center.latitude,
      closeTo(-8.0, 0.01),
    );

    // A sighting at a site half a world away replaces the first.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SpeciesWhereSeenSection)),
    );
    container.read(pins.notifier).state = [
      const SpeciesSitePin(
        siteId: 'z',
        siteName: 'Cozumel',
        latitude: 20.4,
        longitude: -87.0,
        kind: SpeciesPinKind.logged,
        sightingCount: 5,
      ),
    ];
    // The reload, then the new map's first layout.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    final camera = MapCamera.of(tester.element(find.byType(MarkerLayer)));
    expect(camera.center.latitude, closeTo(20.4, 0.01));
    expect(camera.center.longitude, closeTo(-87.0, 0.01));
  });
}
