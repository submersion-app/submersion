import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/presentation/pages/lake_list_page.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_list_folds_provider.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_button.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_controls_sheet.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_legend.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_site_marker.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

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

  testWidgets('the controls sheet stores a reversed direction', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const LakeMapControlsSheet(),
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

  testWidgets('the button stays hidden without the LAKE_MAP flag', (
    tester,
  ) async {
    await tester.pumpWidget(testApp(child: const LakeMapButton()));
    expect(find.byKey(const ValueKey('lakeMapButton')), findsNothing);
  });

  group('LakeListPage', () {
    Future<SharedPreferences> pumpList(
      WidgetTester tester, {
      Map<String, Object> stored = const {},
    }) async {
      SharedPreferences.setMockInitialValues(stored);
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            lakePackManifestProvider.overrideWith(
              (ref) async => lakeManifest(
                waters: [
                  lakeWater(shoreSourceId: 'shore'),
                  lakeWater(id: 'at-zeller', name: 'Zeller See', country: 'AT'),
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

    testWidgets('says so when no pack is published', (tester) async {
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            lakePackManifestProvider.overrideWith((ref) async => null),
          ],
          child: const LakeListPage(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No lake data is available.'), findsOneWidget);
    });

    testWidgets('offers a retry when the manifest fails, which checks the '
        'pack again', (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            lakeLocatorProvider.overrideWith(FixedLakeCoverage.new),
            lakePackManifestProvider.overrideWith((ref) async {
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
  });

  test('the lake controls default to the spike\'s choice', () {
    const c = LakeMapControls();
    expect(c.copyWith(invertY: false).invertY, isFalse);
    expect(c.copyWith(invertY: false).invertX, isTrue);
  });
}
