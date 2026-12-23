import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/pages/lake_list_page.dart';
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
    testWidgets('lists the lakes by name', (tester) async {
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            lakePackManifestProvider.overrideWith(
              (ref) async => lakeManifest(),
            ),
          ],
          child: const LakeListPage(),
        ),
      );
      await tester.pumpAndSettle();
      final names = tester
          .widgetList<ListTile>(find.byType(ListTile))
          .map((t) => (t.title! as Text).data)
          .toList();
      expect(names, ['Alphasee', 'Testsee']);
    });

    testWidgets('stays where it is while a new release is read', (
      tester,
    ) async {
      final published = StateProvider<int>((ref) => 0);
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            lakePackManifestProvider.overrideWith((ref) {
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
