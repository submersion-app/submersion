import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../helpers/mock_providers.dart';

/// Widget tests for [MapAttribution].
///
/// Covers PR review feedback items:
/// 1. Attribution widget must be rendered on each FlutterMap (shipping blocker
///    per OSM, OpenTopoMap, and Esri tile usage policies).
/// 7. A ProviderContainer-style test that flips `mapStyle` and asserts the
///    attribution text reacts accordingly, proving the reactive wiring works.
void main() {
  Widget wrapInMap(List<Override> overrides) {
    return ProviderScope(
      overrides: overrides.cast(),
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: FlutterMap(
            options: MapOptions(initialCenter: LatLng(0, 0), initialZoom: 2),
            children: [MapAttribution()],
          ),
        ),
      ),
    );
  }

  group('MapAttribution', () {
    testWidgets('renders a RichAttributionWidget', (tester) async {
      final overrides = await getBaseOverrides();

      await tester.pumpWidget(wrapInMap(overrides));
      await tester.pumpAndSettle();

      expect(find.byType(RichAttributionWidget), findsOneWidget);
    });

    testWidgets('shows OpenStreetMap attribution by default', (tester) async {
      final overrides = await getBaseOverrides();

      await tester.pumpWidget(wrapInMap(overrides));
      await tester.pumpAndSettle();

      final richWidget = tester.widget<RichAttributionWidget>(
        find.byType(RichAttributionWidget),
      );
      final textSource = richWidget.attributions
          .whereType<TextSourceAttribution>()
          .single;
      expect(textSource.text, contains('OpenStreetMap'));
    });

    testWidgets(
      'attribution text updates when mapStyle switches to OpenTopoMap',
      (tester) async {
        final settings = MockSettingsNotifier();
        final overrides = [settingsProvider.overrideWith((ref) => settings)];

        await tester.pumpWidget(wrapInMap(overrides));
        await tester.pumpAndSettle();

        // Default is OpenStreetMap.
        var richWidget = tester.widget<RichAttributionWidget>(
          find.byType(RichAttributionWidget),
        );
        expect(
          richWidget.attributions
              .whereType<TextSourceAttribution>()
              .single
              .text,
          contains('OpenStreetMap'),
        );

        // Flip to OpenTopoMap; attribution must react.
        await settings.setMapStyle(MapStyle.openTopoMap);
        await tester.pumpAndSettle();

        richWidget = tester.widget<RichAttributionWidget>(
          find.byType(RichAttributionWidget),
        );
        expect(
          richWidget.attributions
              .whereType<TextSourceAttribution>()
              .single
              .text,
          contains('OpenTopoMap'),
        );
      },
    );

    testWidgets('attribution text updates when mapStyle switches to Esri', (
      tester,
    ) async {
      final settings = MockSettingsNotifier();
      final overrides = [settingsProvider.overrideWith((ref) => settings)];

      await tester.pumpWidget(wrapInMap(overrides));
      await tester.pumpAndSettle();

      await settings.setMapStyle(MapStyle.esriSatellite);
      await tester.pumpAndSettle();

      final richWidget = tester.widget<RichAttributionWidget>(
        find.byType(RichAttributionWidget),
      );
      expect(
        richWidget.attributions.whereType<TextSourceAttribution>().single.text,
        contains('Esri'),
      );
    });
  });

  group('where the credits sit', () {
    /// Pumps a phone-sized map and returns the rect of its credits button.
    Future<Rect> creditsButton(
      WidgetTester tester, {
      required bool clearOfFab,
      required bool hasFab,
      Locale locale = const Locale('en'),
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 780);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: (await getBaseOverrides()).cast(),
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              floatingActionButton: hasFab
                  ? FloatingActionButton(onPressed: () {})
                  : null,
              body: FlutterMap(
                options: const MapOptions(
                  initialCenter: LatLng(0, 0),
                  initialZoom: 2,
                ),
                children: [MapAttribution(clearOfFab: clearOfFab)],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.getRect(find.byIcon(Icons.info_outlined));
    }

    testWidgets(
      'in the bottom right corner on a page with no floating button',
      (tester) async {
        final plain = await creditsButton(
          tester,
          clearOfFab: false,
          hasFab: false,
        );
        expect(plain.center.dx, greaterThan(300));
        expect(plain.center.dy, greaterThan(740));

        final page = await creditsButton(
          tester,
          clearOfFab: true,
          hasFab: false,
        );
        expect(page, plain);
      },
    );

    testWidgets('unmoved on a map that does not fill its page, such as a '
        'thumbnail in a list', (tester) async {
      final plain = await creditsButton(
        tester,
        clearOfFab: false,
        hasFab: false,
      );
      final listed = await creditsButton(
        tester,
        clearOfFab: false,
        hasFab: true,
      );
      expect(listed, plain);
    });

    for (final (locale, side, x) in [
      (const Locale('en'), 'left', lessThan(60)),
      (const Locale('ar'), 'right', greaterThan(300)),
    ]) {
      testWidgets('raised at the $side of a floating button '
          '(${locale.languageCode})', (tester) async {
        final plain = await creditsButton(
          tester,
          clearOfFab: false,
          hasFab: false,
          locale: locale,
        );
        final beside = await creditsButton(
          tester,
          clearOfFab: true,
          hasFab: true,
          locale: locale,
        );
        expect(beside.center.dx, x);
        expect(beside.bottom, plain.bottom - 28);
        expect(
          beside.overlaps(tester.getRect(find.byType(FloatingActionButton))),
          isFalse,
        );
      });
    }
  });
}
