import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/features/maps/data/noaa_chart_wms.dart';
import 'package:submersion/features/maps/domain/map_overlay_scope.dart';
import 'package:submersion/features/maps/presentation/widgets/chart_overlay_layers.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/features/maps/presentation/widgets/map_credits_button.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  late MockSettingsNotifier notifier;

  Future<void> pumpButton(
    WidgetTester tester, {
    AppSettings settings = const AppSettings(),
    MapOverlayScope overlays = MapOverlayScope.all,
  }) async {
    notifier = MockSettingsNotifier(settings);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [settingsProvider.overrideWith((ref) => notifier)],
        child: Align(
          alignment: Alignment.topRight,
          child: MapCornerControls(
            moreButton: MapCreditsButton(overlays: overlays),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Finder button() => find.byTooltip('Map credits');

  testWidgets('sits under the layers button and opens and closes', (
    tester,
  ) async {
    await pumpButton(tester);
    expect(
      tester.getCenter(button()).dy,
      greaterThan(tester.getBottomLeft(find.byTooltip('Map layers')).dy),
    );
    expect(find.text('© OpenStreetMap contributors'), findsNothing);

    await tester.tap(button());
    await tester.pumpAndSettle();
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);

    await tester.tap(button());
    await tester.pumpAndSettle();
    expect(find.text('© OpenStreetMap contributors'), findsNothing);
  });

  testWidgets('follows the map style and the overlay switches', (tester) async {
    await pumpButton(tester);
    await tester.tap(button());
    await tester.pumpAndSettle();
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.text(kNoaaChartCredit), findsNothing);

    await notifier.setMapStyle(MapStyle.esriSatellite);
    await notifier.setMapNoaaCharts(true);
    await notifier.setMapSeamarks(true);
    await tester.pumpAndSettle();

    expect(find.text('© OpenStreetMap contributors'), findsNothing);
    expect(find.text('© Esri, Maxar, Earthstar Geographics'), findsOneWidget);
    expect(find.text(kNoaaChartCredit), findsOneWidget);
    expect(find.text(kSeamarkCredit), findsOneWidget);
  });

  testWidgets('leaves out overlays the map does not draw', (tester) async {
    await pumpButton(
      tester,
      settings: const AppSettings(mapNoaaCharts: true, mapSeamarks: true),
      overlays: MapOverlayScope.none,
    );
    await tester.tap(button());
    await tester.pumpAndSettle();

    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.text(kNoaaChartCredit), findsNothing);
    expect(find.text(kSeamarkCredit), findsNothing);
  });
}
