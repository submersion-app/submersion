import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/bathymetry/presentation/depth_contours_layer.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/maps/presentation/widgets/chart_overlay_layers.dart';
import 'package:submersion/features/maps/presentation/widgets/submersion_map_layers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  Future<List<TileLayer>> pumpLayers(
    WidgetTester tester, {
    required MapOverlayScope overlays,
    MapStyle style = MapStyle.nautical,
    bool seamarks = true,
    bool noaa = true,
    DepthUnit depthUnit = DepthUnit.meters,
    bool depth = false,
    double zoom = 12,
  }) async {
    final notifier = MockSettingsNotifier(
      const AppSettings().copyWith(
        mapStyle: style,
        mapSeamarks: seamarks,
        mapNoaaCharts: noaa,
        depthUnit: depthUnit,
        seascapeAppearance: SeascapeAppearance(mapDepthOverlay: depth),
      ),
    );
    await tester.pumpWidget(
      testApp(
        overrides: [settingsProvider.overrideWith((ref) => notifier)],
        child: FlutterMap(
          options: MapOptions(
            initialCenter: const LatLng(25.01, -80.37),
            initialZoom: zoom,
          ),
          children: [SubmersionMapLayers(overlays: overlays)],
        ),
      ),
    );
    await tester.pump();
    return tester.widgetList<TileLayer>(find.byType(TileLayer)).toList();
  }

  String? sourceOf(TileLayer layer) =>
      layer.urlTemplate ?? layer.wmsOptions?.otherParameters['f'];

  testWidgets('layers come in order: basemap, labels, NOAA, seamarks', (
    tester,
  ) async {
    final layers = await pumpLayers(tester, overlays: MapOverlayScope.all);
    expect(layers, hasLength(4));
    expect(layers[0].urlTemplate, contains('World_Ocean_Base'));
    expect(layers[1].urlTemplate, contains('World_Ocean_Reference'));
    expect(layers[2].wmsOptions, isNotNull);
    expect(layers[3].urlTemplate, contains('openseamap'));
    expect(layers.map(sourceOf), everyElement(isNotNull));
  });

  testWidgets('every Ocean layer stops fetching at zoom 13', (tester) async {
    final layers = await pumpLayers(tester, overlays: MapOverlayScope.all);
    expect(layers[0].maxNativeZoom, 13);
    expect(layers[1].maxNativeZoom, 13);
  });

  testWidgets('no layer hides itself before the map stops zooming', (
    tester,
  ) async {
    // Most maps zoom to 18. A layer whose maxZoom sits below that draws
    // nothing there, so each layer stretches its last real zoom instead.
    final layers = await pumpLayers(tester, overlays: MapOverlayScope.all);
    expect(layers, hasLength(4));
    for (final layer in layers) {
      expect(layer.maxZoom, greaterThanOrEqualTo(18));
    }
  });

  testWidgets('a chart tile that fails is loaded again too', (tester) async {
    final layers = await pumpLayers(tester, overlays: MapOverlayScope.all);
    expect(layers, hasLength(4));
    for (final layer in layers) {
      expect(layer.errorTileCallback, isNotNull);
      expect(
        layer.evictErrorTileStrategy,
        EvictErrorTileStrategy.notVisibleRespectMargin,
      );
    }
  });

  testWidgets('a basemap tile that fails is loaded again', (tester) async {
    // A map that never moves would otherwise keep the hole for good
    // (issue #5442): the retrier reloads it where it stands, and a map that
    // moves drops it once out of view, to ask afresh when it returns.
    final layers = await pumpLayers(
      tester,
      overlays: MapOverlayScope.none,
      style: MapStyle.nautical,
    );
    expect(layers, hasLength(2));
    for (final layer in layers) {
      expect(layer.errorTileCallback, isNotNull);
      expect(
        layer.evictErrorTileStrategy,
        EvictErrorTileStrategy.notVisibleRespectMargin,
      );
    }
  });

  testWidgets('a thumbnail keeps its own zoom cap', (tester) async {
    await tester.pumpWidget(
      testApp(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => MockSettingsNotifier(
              const AppSettings().copyWith(mapStyle: MapStyle.openStreetMap),
            ),
          ),
        ],
        child: const FlutterMap(
          options: MapOptions(initialCenter: LatLng(25, -80)),
          children: [
            SubmersionMapLayers(
              overlays: MapOverlayScope.none,
              maxZoomOverride: 15,
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(tester.widget<TileLayer>(find.byType(TileLayer)).maxZoom, 15);
  });

  testWidgets('switches that are off draw nothing', (tester) async {
    final layers = await pumpLayers(
      tester,
      overlays: MapOverlayScope.all,
      style: MapStyle.openStreetMap,
      seamarks: false,
      noaa: false,
    );
    expect(layers, hasLength(1));
    expect(layers.single.urlTemplate, contains('openstreetmap'));
  });

  testWidgets('thumbnails get the basemap only', (tester) async {
    final layers = await pumpLayers(tester, overlays: MapOverlayScope.none);
    expect(layers, hasLength(2)); // Ocean Base and its labels
    expect(layers.where((l) => l.wmsOptions != null), isEmpty);
  });

  testWidgets('a depth-only map shows no NOAA charts or seamarks', (
    tester,
  ) async {
    final layers = await pumpLayers(
      tester,
      overlays: MapOverlayScope.depthOnly,
      style: MapStyle.openStreetMap,
    );
    expect(layers, hasLength(1));
  });

  testWidgets('NOAA follows the diver depth unit', (tester) async {
    final feet = await pumpLayers(
      tester,
      overlays: MapOverlayScope.all,
      style: MapStyle.openStreetMap,
      seamarks: false,
      depthUnit: DepthUnit.feet,
    );
    expect(
      feet[1].wmsOptions!.otherParameters['display_params'],
      contains('"value":2'),
    );
  });

  testWidgets('depth is drawn on maps that may show it, never on thumbnails', (
    tester,
  ) async {
    await pumpLayers(tester, overlays: MapOverlayScope.all);
    expect(find.byType(DepthContoursLayer), findsOneWidget);
    await pumpLayers(tester, overlays: MapOverlayScope.depthOnly);
    expect(find.byType(DepthContoursLayer), findsOneWidget);
    await pumpLayers(tester, overlays: MapOverlayScope.none);
    expect(find.byType(DepthContoursLayer), findsNothing);
  });

  double? noaaOpacity(WidgetTester tester) {
    final noaa = find.byWidgetPredicate(
      (w) => w is TileLayer && w.wmsOptions != null,
    );
    final opacity = find.ancestor(of: noaa, matching: find.byType(Opacity));
    if (opacity.evaluate().isEmpty) return null;
    return tester.widget<Opacity>(opacity.first).opacity;
  }

  testWidgets('NOAA charts let depth contours show through', (tester) async {
    await pumpLayers(tester, overlays: MapOverlayScope.all, depth: true);
    expect(noaaOpacity(tester), kNoaaChartOverDepthOpacity);
    expect(kNoaaChartOverDepthOpacity, lessThan(1));
  });

  testWidgets('NOAA charts stay solid while depth contours are off', (
    tester,
  ) async {
    await pumpLayers(tester, overlays: MapOverlayScope.all);
    expect(noaaOpacity(tester), 1);
  });

  testWidgets('NOAA charts stay solid further out than depth is drawn', (
    tester,
  ) async {
    await pumpLayers(
      tester,
      overlays: MapOverlayScope.all,
      depth: true,
      zoom: kDepthMinZoom - 2,
    );
    expect(noaaOpacity(tester), 1);
  });
}
