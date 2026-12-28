import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_catalogue_section.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../helpers/mock_providers.dart';
import 'lake_map_fixtures.dart';

List<LakeWater> _waters() => [
  lakeWater(),
  lakeWater(id: 'ch-alpha', name: 'Alphasee'),
  lakeWater(
    id: 'ch-border',
    name: 'Bodensee',
    otherCountries: const ['DE', 'AT'],
  ),
  lakeWater(id: 'at-zeller', name: 'Zeller See', country: 'AT'),
];

/// Pumps [child] in a router that also knows a lake's map, with the lake
/// pack given by [overrides].
Future<List<String>> _pump(
  WidgetTester tester,
  Widget child,
  List<Override> overrides, {
  Size size = const Size(390, 844),
  bool settle = true,
  bool usable = true,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final opened = <String>[];
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(body: child),
      ),
      GoRoute(
        path: '/sites/lakes/:id',
        builder: (_, state) {
          opened.add(state.pathParameters['id']!);
          return Scaffold(body: Text('lake map ${state.pathParameters['id']}'));
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await getBaseOverrides(),
        // A device that can draw the lake map, unless a test says not.
        lakeMapUsableProvider.overrideWithValue(usable),
        ...overrides,
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }
  return opened;
}

void main() {
  group('the lake pack', () {
    testWidgets('still on its way says so', (tester) async {
      await _pump(tester, LakeCatalogueCountries(onCountry: (_) {}), [
        ...lakeListOverrides(
          null,
          screen: () => Completer<LakePackManifest?>().future,
        ),
        lakePackPendingProvider.overrideWithValue(LakePackCheck.running),
      ], settle: false);

      expect(find.textContaining('Loading lake data'), findsOneWidget);
    });

    testWidgets('that could not be reached offers to try again', (
      tester,
    ) async {
      var reads = 0;
      await _pump(
        tester,
        LakeCatalogueCountries(onCountry: (_) {}),
        lakeListOverrides(
          null,
          screen: () async {
            reads++;
            throw const LakePackException(
              LakePackFailure.network,
              'no network',
            );
          },
        ),
      );

      expect(
        find.text(
          'The lake could not be loaded. Check the connection and try again.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(reads, 2);
    });

    testWidgets('asked for again shows that it is trying, not the error '
        'it still holds', (tester) async {
      var reads = 0;
      final second = Completer<LakePackManifest?>();
      await _pump(
        tester,
        LakeCatalogueCountries(onCountry: (_) {}),
        lakeListOverrides(
          null,
          screen: () {
            if (reads++ == 0) {
              throw const LakePackException(
                LakePackFailure.network,
                'no network',
              );
            }
            return second.future;
          },
        ),
      );

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.text('Retry'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      second.complete(lakeManifest(waters: _waters()));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('lakeCatalogueCountry_CH')),
        findsOneWidget,
      );
    });

    testWidgets('that holds no lake says there is no lake data', (
      tester,
    ) async {
      await _pump(
        tester,
        LakeCatalogueCountries(onCountry: (_) {}),
        lakeListOverrides(null),
      );

      expect(find.text('No lake data is available.'), findsOneWidget);
    });

    testWidgets('of a country says the same when it holds none', (
      tester,
    ) async {
      await _pump(
        tester,
        const LakeCatalogueLakes(country: 'CH', place: 'Switzerland'),
        lakeListOverrides(lakeManifest(waters: const [])),
      );

      expect(find.text('No lake data is available.'), findsOneWidget);
    });
  });

  group('the countries', () {
    testWidgets('are listed by name with their number of lakes, a border '
        'lake counting in each of its countries', (tester) async {
      final chosen = <String>[];
      await _pump(
        tester,
        LakeCatalogueCountries(onCountry: chosen.add),
        lakeListOverrides(lakeManifest(waters: _waters())),
      );

      double top(String code) => tester
          .getTopLeft(find.byKey(ValueKey('lakeCatalogueCountry_$code')))
          .dy;
      expect(top('AT'), lessThan(top('DE')));
      expect(top('DE'), lessThan(top('CH')));
      Finder countOf(String code, String count) => find.descendant(
        of: find.byKey(ValueKey('lakeCatalogueCountry_$code')),
        matching: find.text(count),
      );
      expect(countOf('AT', '2'), findsOneWidget);
      expect(countOf('DE', '1'), findsOneWidget);
      expect(countOf('CH', '3'), findsOneWidget);

      await tester.tap(find.text('Switzerland'));
      expect(chosen, ['CH']);
    });

    testWidgets('say how many of their lakes are on the device', (
      tester,
    ) async {
      await _pump(
        tester,
        LakeCatalogueCountries(onCountry: (_) {}),
        lakeListOverrides(
          lakeManifest(waters: _waters()),
          offline: const {'ch-test': LakeOfflineState.current},
          partial: const {'ch-alpha': 512},
        ),
      );

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('lakeCatalogueCountry_CH')),
          matching: find.text('1 offline · 1 unfinished'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('lakeCatalogueCountry_AT')),
          matching: find.textContaining('offline'),
        ),
        findsNothing,
      );
    });
  });

  group('a country\'s lakes', () {
    testWidgets('are listed by name, a border lake among them', (tester) async {
      await _pump(
        tester,
        const LakeCatalogueLakes(country: 'AT', place: 'Austria'),
        lakeListOverrides(lakeManifest(waters: _waters())),
      );

      expect(find.byType(LakeOfflineTile), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('Bodensee')).dy,
        lessThan(tester.getTopLeft(find.text('Zeller See')).dy),
      );
      expect(find.text('Testsee'), findsNothing);
      expect(find.text('Search in Austria'), findsOneWidget);
    });

    testWidgets('stay, with their place and the typed words, while the '
        'lake pack is read again', (tester) async {
      // What the background check for a newer release does.
      var reads = 0;
      final pack = lakeManifest(
        waters: [
          for (var i = 10; i < 60; i++) lakeWater(id: 'ch-$i', name: 'See $i'),
          lakeWater(id: 'ch-other', name: 'Rotsee'),
        ],
      );
      await _pump(
        tester,
        const LakeCatalogueLakes(country: 'CH', place: 'Switzerland'),
        lakeListOverrides(
          pack,
          screen: () => reads++ == 0
              ? Future.value(pack)
              : Completer<LakePackManifest?>().future,
        ),
      );
      await tester.enterText(
        find.byKey(const ValueKey('lakeCatalogueNarrow')),
        'see',
      );
      await tester.pump();
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pumpAndSettle();
      ScrollPosition position() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      final before = position().pixels;
      expect(before, greaterThan(0));

      ProviderScope.containerOf(
        tester.element(find.byType(LakeCatalogueLakes)),
      ).invalidate(lakeScreenManifestProvider);
      await tester.pump();
      await tester.pump();

      expect(reads, 2);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(position().pixels, before);
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('lakeCatalogueNarrow')),
            )
            .controller!
            .text,
        'see',
      );
      expect(find.text('Rotsee'), findsNothing);
    });

    testWidgets('a lake opens its map, and its download button downloads '
        'without opening it', (tester) async {
      final downloads = RecordingLakeDownloads();
      final opened = await _pump(
        tester,
        const LakeCatalogueLakes(country: 'CH', place: 'Switzerland'),
        lakeListOverrides(
          lakeManifest(waters: _waters()),
          downloads: downloads,
        ),
      );

      await tester.tap(
        find.byKey(const ValueKey('lakeOfflineDownload_ch-alpha')),
      );
      await tester.pumpAndSettle();
      expect(downloads.calls, ['download ch-alpha']);
      expect(opened, isEmpty);

      await tester.tap(find.text('Alphasee'));
      await tester.pumpAndSettle();
      expect(opened, ['ch-alpha']);
      expect(find.text('lake map ch-alpha'), findsOneWidget);
    });

    testWidgets('on a device that cannot draw the lake map a lake still '
        'downloads, and its row opens nothing', (tester) async {
      final downloads = RecordingLakeDownloads();
      final opened = await _pump(
        tester,
        const LakeCatalogueLakes(country: 'CH', place: 'Switzerland'),
        lakeListOverrides(
          lakeManifest(waters: _waters()),
          downloads: downloads,
        ),
        usable: false,
      );

      await tester.tap(find.text('Alphasee'));
      await tester.pumpAndSettle();
      expect(opened, isEmpty);

      await tester.tap(
        find.byKey(const ValueKey('lakeOfflineDownload_ch-alpha')),
      );
      await tester.pumpAndSettle();
      expect(downloads.calls, ['download ch-alpha']);
    });

    testWidgets('a lake the diver has sites in says how many', (tester) async {
      await _pump(
        tester,
        const LakeCatalogueLakes(country: 'CH', place: 'Switzerland'),
        lakeListOverrides(
          lakeManifest(waters: _waters()),
          siteCounts: const {'ch-test': 1, 'ch-alpha': 3},
        ),
      );

      Finder noteOf(String id, String note) => find.descendant(
        of: find.byKey(ValueKey('lakeCatalogueLake_$id')),
        matching: find.text(note),
      );
      expect(noteOf('ch-test', '1 of your sites'), findsOneWidget);
      expect(noteOf('ch-alpha', '3 of your sites'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('lakeCatalogueLake_ch-border')),
          matching: find.textContaining('of your sites'),
        ),
        findsNothing,
      );
    });

    testWidgets('words narrow the lakes by name, ignoring case and accents', (
      tester,
    ) async {
      await _pump(
        tester,
        const LakeCatalogueLakes(country: 'CH', place: 'Switzerland'),
        lakeListOverrides(
          lakeManifest(
            waters: [
              lakeWater(id: 'ch-z', name: 'Zürichsee'),
              lakeWater(id: 'ch-alpha', name: 'Alphasee'),
            ],
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'ZURICH');
      await tester.pumpAndSettle();
      expect(find.text('Zürichsee'), findsOneWidget);
      expect(find.text('Alphasee'), findsNothing);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('Nothing here matches "zzz".'), findsOneWidget);
    });

    testWidgets('words narrow the lakes in any order, with other words '
        'between them in the name', (tester) async {
      await _pump(
        tester,
        const LakeCatalogueLakes(country: 'FR', place: 'France'),
        lakeListOverrides(
          lakeManifest(
            waters: [
              lakeWater(
                id: 'fr-gerardmer',
                name: 'Lac de Gérardmer',
                country: 'FR',
              ),
              lakeWater(id: 'fr-annecy', name: "Lac d'Annecy", country: 'FR'),
            ],
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'lac gerardmer');
      await tester.pumpAndSettle();
      expect(find.text('Lac de Gérardmer'), findsOneWidget);
      expect(find.text("Lac d'Annecy"), findsNothing);

      await tester.enterText(find.byType(TextField), 'annecy lac');
      await tester.pumpAndSettle();
      expect(find.text("Lac d'Annecy"), findsOneWidget);
      expect(find.text('Lac de Gérardmer'), findsNothing);
    });

    testWidgets('a very long lake name stays inside its row on a narrow '
        'phone', (tester) async {
      final name = 'Lake ${'Very ' * 12}Long Name';
      expect(name.length, greaterThan(60));
      await _pump(
        tester,
        const LakeCatalogueLakes(country: 'CH', place: 'Switzerland'),
        lakeListOverrides(
          lakeManifest(waters: [lakeWater(name: name)]),
          siteCounts: const {'ch-test': 12},
        ),
        size: const Size(320, 640),
      );

      final row = tester.getRect(
        find.byKey(const ValueKey('lakeCatalogueLake_ch-test')),
      );
      final title = tester.getRect(find.text(name));
      final button = tester.getRect(
        find.byKey(const ValueKey('lakeOfflineDownload_ch-test')),
      );
      expect(row.width, 320);
      expect(title.left, greaterThanOrEqualTo(row.left));
      expect(title.right, lessThanOrEqualTo(button.left));
      expect(button.right, lessThanOrEqualTo(row.right));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pack of thousands of lakes in one country builds only '
        'the rows on screen', (tester) async {
      await _pump(
        tester,
        const LakeCatalogueLakes(country: 'CH', place: 'Switzerland'),
        lakeListOverrides(
          lakeManifest(
            waters: [
              for (var i = 0; i < 2000; i++)
                lakeWater(id: 'ch-$i', name: 'Lake ${'$i'.padLeft(4, '0')}'),
            ],
          ),
        ),
      );

      expect(find.text('Lake 0000'), findsOneWidget);
      expect(
        find.byType(LakeOfflineTile, skipOffstage: false).evaluate().length,
        lessThan(40),
      );
    });
  });
}
