import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/terrain_controls_section.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/pages/lake_list_page.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_list_folds_provider.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_button.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_legend.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_site_marker.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

/// Stands for the coverage a background check publishes.
class _Release extends Notifier<int> {
  @override
  int build() => 0;

  void publish() => state++;
}

void main() {
  const english = Locale('en');

  testWidgets('the legend labels depths in the diver\'s unit', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: [
          unitFormatterProvider.overrideWithValue(
            const UnitFormatter(AppSettings(depthUnit: DepthUnit.feet)),
          ),
        ],
        child: const LakeMapLegend(),
      ),
    );
    expect(find.text('0ft'), findsOneWidget);
    expect(find.textContaining('820ft+'), findsOneWidget); // 250 m
  });

  testWidgets('a banded ramp shows as the flat steps the ground has', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: [
          unitFormatterProvider.overrideWithValue(
            const UnitFormatter(AppSettings()),
          ),
        ],
        child: const LakeMapLegend(deepestMeters: 40, bands: 10),
      ),
    );
    final steps = tester
        .widgetList<ColoredBox>(
          find.descendant(
            of: find.byKey(const ValueKey('lakeMapLegendBands')),
            matching: find.byType(ColoredBox),
          ),
        )
        .toList();
    expect(steps, hasLength(10));
    // The middle of the first tenth of the 250 m ramp: 12.5 m, half way
    // between the stops at 5 m and 20 m.
    expect(steps.first.color.r, closeTo((0.58 + 0.31) / 2, 1e-6));
    expect(steps.first.color.g, closeTo((0.86 + 0.70) / 2, 1e-6));
    expect(steps.first.color.b, closeTo((0.84 + 0.79) / 2, 1e-6));
    expect(find.textContaining('40m+'), findsOneWidget);
  });

  testWidgets('the legend grows with very large text', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: [
          unitFormatterProvider.overrideWithValue(
            const UnitFormatter(AppSettings()),
          ),
        ],
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(3.12)),
            child: const Center(child: LakeMapLegend()),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final card = tester.getRect(find.byKey(const ValueKey('lakeMapLegend')));
    final deepest = tester.getRect(find.textContaining('250m+'));
    expect(deepest.bottom, lessThanOrEqualTo(card.bottom));
  });

  testWidgets('the credit names each licence holder once', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: english,
        child: LakeMapAttribution(
          sources: [
            lakeSource('a', 'Survey A'),
            lakeSource('b', 'Survey A'),
            lakeSource('c', 'Survey B'),
          ],
        ),
      ),
    );
    expect(find.text('Depth data: Survey A, Survey B'), findsOneWidget);
  });

  testWidgets('no credit without sources', (tester) async {
    await tester.pumpWidget(
      testApp(child: const LakeMapAttribution(sources: [])),
    );
    expect(find.byKey(const ValueKey('lakeMapAttribution')), findsNothing);
  });

  testWidgets('the imagery credit stands below the depth credit', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: english,
        child: LakeMapAttribution(
          sources: [lakeSource('a', 'Survey A')],
          imageryCredit: '© Imagery Co',
        ),
      ),
    );
    expect(find.text('Depth data: Survey A'), findsOneWidget);
    expect(find.text('© Imagery Co'), findsOneWidget);
  });

  testWidgets('an imagery credit shows without depth sources too', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        child: const LakeMapAttribution(
          sources: [],
          imageryCredit: '© Imagery Co',
        ),
      ),
    );
    expect(find.text('© Imagery Co'), findsOneWidget);
  });

  testWidgets('the controls section stores a reversed direction', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const TerrainControlsSection(lakeRenderer: true),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('lakeMapInvertGrab')));
    await tester.pumpAndSettle();
    expect(prefs.getBool('lake_map_invert_grab'), isTrue);
    final tile = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey('lakeMapInvertGrab')),
    );
    expect(tile.value, isTrue);
  });

  testWidgets('a site marker shows its name and reports a tap', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      testApp(
        child: Center(
          child: LakeSiteMarker(label: 'Steilwand', onTap: () => tapped++),
        ),
      ),
    );
    expect(find.text('Steilwand'), findsOneWidget);
    await tester.tap(find.text('Steilwand'));
    expect(tapped, 1);
  });

  testWidgets('a site marker is read once, as a button', (tester) async {
    final semantics = tester.ensureSemantics();
    var tapped = 0;
    await tester.pumpWidget(
      testApp(
        child: Center(
          child: LakeSiteMarker(label: 'Steilwand', onTap: () => tapped++),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.byType(LakeSiteMarker)),
      isSemantics(label: 'Steilwand', isButton: true, hasTapAction: true),
    );
    tester.semantics.tap(find.semantics.byLabel('Steilwand'));
    expect(tapped, 1);
    semantics.dispose();
  });

  /// Pumps the button on a device that can draw the lake map, or cannot;
  /// null asks the device itself.
  Future<void> pumpButton(
    WidgetTester tester, {
    bool? canDraw = true,
    bool offered = true,
    bool foundUnsupported = false,
  }) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const LakeMapButton()),
        GoRoute(path: '/sites/lakes', builder: (_, _) => const Text('lakes')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: [
          if (canDraw != null)
            lakeRendererAvailableProvider.overrideWithValue(canDraw),
          if (!offered) lakeMapOfferedProvider.overrideWithValue(false),
          if (foundUnsupported)
            lakeRendererUnsupportedProvider.overrideWith((ref) => true),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  final button = find.byKey(const ValueKey('lakeMapButton'));

  testWidgets('a native build offers the lake map by default', (tester) async {
    await pumpButton(tester);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('lakes'), findsOneWidget);
  });

  testWidgets('no button where the lake map cannot be shown', (tester) async {
    await pumpButton(tester, canDraw: false);
    expect(button, findsNothing, reason: 'no Flutter GPU');
    await tester.pumpWidget(const SizedBox());
    await pumpButton(tester, offered: false);
    expect(button, findsNothing, reason: 'left out of the build');
    await tester.pumpWidget(const SizedBox());
    await pumpButton(tester, foundUnsupported: true);
    expect(button, findsNothing, reason: 'a lake view failed to start');
  });

  testWidgets('a device without Flutter GPU, as the test engine is, says so '
      'without an error', (tester) async {
    await pumpButton(tester, canDraw: null);
    expect(button, findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('LakeListPage', () {
    /// Preferences with Switzerland's lakes open.
    Future<SharedPreferences> openSwitzerland() {
      SharedPreferences.setMockInitialValues({
        LakeListOpenCountriesNotifier.storageKey: ['CH'],
      });
      return SharedPreferences.getInstance();
    }

    Future<SharedPreferences> pumpList(
      WidgetTester tester, {
      Map<String, Object> stored = const {},
      List<LakeWater>? waters,
    }) async {
      SharedPreferences.setMockInitialValues(stored);
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            lakeScreenManifestProvider.overrideWith(
              (ref) async => lakeManifest(
                waters:
                    waters ??
                    [
                      lakeWater(shoreSourceId: 'shore'),
                      lakeWater(
                        id: 'at-zeller',
                        name: 'Zeller See',
                        country: 'AT',
                      ),
                      lakeWater(id: 'ch-alpha', name: 'Alphasee'),
                    ],
              ),
            ),
          ],
          child: const LakeListPage(),
        ),
      );
      await tester.pumpAndSettle();
      return prefs;
    }

    List<String?> shownLakes(WidgetTester tester) => tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((t) => (t.title! as Text).data)
        .toList();

    testWidgets('groups the lakes by country, every country folded', (
      tester,
    ) async {
      await pumpList(tester);
      expect(
        tester.getTopLeft(find.text('Austria')).dy,
        lessThan(tester.getTopLeft(find.text('Switzerland')).dy),
      );
      expect(find.text('2 lakes'), findsOneWidget);
      expect(find.text('1 lake'), findsOneWidget);
      expect(shownLakes(tester), isEmpty);
    });

    testWidgets('an opened country shows its lakes by name and stays open', (
      tester,
    ) async {
      final prefs = await pumpList(tester);
      await tester.tap(find.text('Switzerland'));
      await tester.pumpAndSettle();
      expect(shownLakes(tester), ['Alphasee', 'Testsee']);
      expect(prefs.getStringList(LakeListOpenCountriesNotifier.storageKey), [
        'CH',
      ]);

      await tester.tap(find.text('Switzerland'));
      await tester.pumpAndSettle();
      expect(shownLakes(tester), isEmpty);
    });

    testWidgets('a country opened before shows open', (tester) async {
      await pumpList(
        tester,
        stored: {
          LakeListOpenCountriesNotifier.storageKey: ['AT'],
        },
      );
      expect(shownLakes(tester), ['Zeller See']);
    });

    testWidgets('a border lake shows under each of its open countries', (
      tester,
    ) async {
      await pumpList(
        tester,
        stored: {
          LakeListOpenCountriesNotifier.storageKey: ['AT', 'CH'],
        },
        waters: [
          lakeWater(
            id: 'ch-bodensee',
            name: 'Bodensee',
            otherCountries: ['AT'],
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.text('1 lake'), findsNWidgets(2));
      expect(shownLakes(tester), ['Bodensee', 'Bodensee']);
      final keys = tester
          .widgetList<ListTile>(find.byType(ListTile))
          .map((tile) => tile.key)
          .toSet();
      expect(keys, hasLength(2), reason: 'each row has a key of its own');
    });

    testWidgets('stays where it is while a new release is read', (
      tester,
    ) async {
      final published = StateProvider<int>((ref) => 0);
      final prefs = await openSwitzerland();
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            lakeScreenManifestProvider.overrideWith((ref) {
              if (ref.watch(published) > 0) {
                return Completer<LakePackManifest?>().future;
              }
              return Future.value(
                lakeManifest(
                  waters: [
                    for (var i = 10; i < 60; i++)
                      lakeWater(id: 'ch-$i', name: 'See $i'),
                  ],
                ),
              );
            }),
          ],
          child: const LakeListPage(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -800));
      await tester.pumpAndSettle();
      ScrollPosition position() =>
          tester.state<ScrollableState>(find.byType(Scrollable)).position;
      final before = position().pixels;
      expect(before, greaterThan(0));
      ProviderScope.containerOf(
        tester.element(find.byType(LakeListPage)),
      ).read(published.notifier).state++;
      await tester.pump();
      await tester.pump();
      expect(position().pixels, before);
    });

    testWidgets('says so when no pack is published', (tester) async {
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            lakeScreenManifestProvider.overrideWith((ref) async => null),
          ],
          child: const LakeListPage(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No lake data is available.'), findsOneWidget);
    });

    testWidgets('shows a network failure at once', (tester) async {
      // Not retried in the background: a retried failure is loading with
      // its error, and when() showed a spinner while the diver was offline.
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            lakeScreenManifestProvider.overrideWith(
              (ref) async =>
                  throw const LakePackException(LakePackFailure.network),
            ),
          ],
          child: const LakeListPage(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Retry'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('offers a retry when the manifest fails', (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            lakeScreenManifestProvider.overrideWith((ref) async {
              calls++;
              throw Exception('offline');
            }),
          ],
          child: const LakeListPage(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(calls, greaterThan(1));
    });

    testWidgets('a retry shows that it is trying', (tester) async {
      var calls = 0;
      final second = Completer<LakePackManifest?>();
      final prefs = await openSwitzerland();
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            lakeScreenManifestProvider.overrideWith((ref) {
              if (calls++ == 0) throw Exception('offline');
              return second.future;
            }),
          ],
          child: const LakeListPage(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.text('Retry'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      second.complete(lakeManifest());
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Testsee'), findsOneWidget);
    });

    testWidgets('new coverage does not reset the list', (tester) async {
      // What the background check does: it publishes the release again, and
      // the manifest is read anew from it.
      final coverage = NotifierProvider<_Release, int>(_Release.new);
      final prefs = await openSwitzerland();
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            lakeScreenManifestProvider.overrideWith((ref) async {
              ref.watch(coverage);
              await Future<void>.delayed(const Duration(milliseconds: 20));
              return lakeManifest(
                waters: [
                  for (var i = 10; i < 60; i++)
                    lakeWater(id: 'ch-$i', name: 'See $i'),
                ],
              );
            }),
          ],
          child: const LakeListPage(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pump();
      expect(find.text('See 10'), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(LakeListPage)),
      );
      container.read(coverage.notifier).publish();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('See 10'), findsNothing, reason: 'back at the top');
    });
  });

  test('the lake controls default to the spike\'s choice', () {
    const c = LakeMapControls();
    expect(c.copyWith(invertY: false).invertY, isFalse);
    expect(c.copyWith(invertY: false).invertX, isTrue);
  });
}
