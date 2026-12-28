import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/terrain_controls_section.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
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

  test('the lake controls default to the spike\'s choice', () {
    const c = LakeMapControls();
    expect(c.copyWith(invertY: false).invertY, isFalse);
    expect(c.copyWith(invertY: false).invertX, isTrue);
  });
}
