import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Pumps [layer] the way the Insights map page hosts it: its map layer in a
/// map, its legend block and options under the map, and its card for the
/// selected mark. No tiles are drawn, so nothing animates forever.
///
/// As on the page, a tap nothing on the map takes clears the selection, and
/// a layer can ask for its bounds to be framed ([onFrame], or
/// [onFrameAround] for the longitude they are measured from too).
///
/// Returns the container, for reading and setting providers.
Future<ProviderContainer> pumpMapLayer(
  WidgetTester tester,
  InsightsMapLayer layer, {
  List<Object> overrides = const [],
  List<InsightsMapLayer> alsoDrawn = const [],
  LatLng center = const LatLng(12.1, -68.28),
  double zoom = 11,
  Size size = const Size(900, 900),
  AppSettings settings = const AppSettings(),
  Locale locale = const Locale('en'),
  double? textScale,
  void Function(LatLngBounds bounds)? onFrame,
  void Function(LatLngBounds bounds, double worldCentre)? onFrameAround,
  double coveredBottom = 0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  // A scope keeps what its providers already computed, so a second pump in
  // one test starts from an empty tree to get a new scope and new data.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    testApp(
      locale: locale,
      overrides: [
        ...await getBaseOverrides(
          settingsNotifier: MockSettingsNotifier(settings),
        ),
        ...overrides,
      ],
      child: Consumer(
        builder: (context, ref, _) {
          final legend = layer.buildLegend(context);
          final options = layer.buildOptions(context);
          final page = Column(
            children: [
              Expanded(
                child: InsightsMapFrame(
                  coveredBottom: coveredBottom,
                  zoomToBounds:
                      (
                        bounds, {
                        maxZoom = kInsightsClusterMaxZoom,
                        worldCentre = 0,
                      }) {
                        onFrame?.call(bounds);
                        onFrameAround?.call(bounds, worldCentre);
                      },
                  child: FlutterMap(
                    options: MapOptions(
                      initialCenter: center,
                      initialZoom: zoom,
                      maxZoom: 19,
                      onTap: (_, _) =>
                          ref.read(selectedMapItemProvider.notifier).state =
                              null,
                    ),
                    children: [
                      for (final l in [...alsoDrawn, layer])
                        KeyedSubtree(
                          key: ValueKey('draw_${l.id}'),
                          child: l.buildMapLayer(context),
                        ),
                    ],
                  ),
                ),
              ),
              ?options,
              ?legend,
              Consumer(
                builder: (context, ref, _) {
                  final selection = ref.watch(selectedMapItemProvider);
                  if (selection == null || selection.layerId != layer.id) {
                    return const SizedBox.shrink();
                  }
                  return layer.buildCardFor(context, selection) ??
                      const SizedBox.shrink();
                },
              ),
            ],
          );
          // Left to the platform's own scale unless the test gives one.
          if (textScale == null) return page;
          return MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: page,
          );
        },
      ),
    ),
  );
  await settleMap(tester);
  return ProviderScope.containerOf(tester.element(find.byType(FlutterMap)));
}

/// Lets futures and the cluster layer's first layout land. Never
/// pumpAndSettle: a map can animate without end.
Future<void> settleMap(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

/// Moves the map to [zoom] (and [center] when given) and settles.
Future<void> moveMap(
  WidgetTester tester, {
  required double zoom,
  LatLng? center,
}) async {
  final controller = MapController.of(
    tester.element(find.byType(MobileLayerTransformer).first),
  );
  controller.move(center ?? controller.camera.center, zoom);
  await settleMap(tester);
}

/// What [layer] reports as its frame points once its data has loaded, read
/// through a consumer the way the page reads it.
Future<List<LatLng>?> readFramePoints(
  WidgetTester tester,
  InsightsMapLayer layer, {
  List<Object> overrides = const [],
}) async {
  List<LatLng>? points;
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides.cast(),
      child: Consumer(
        builder: (context, ref, _) {
          points = layer.watchFramePoints(ref);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  // As long as a layer's own pump: a layer may wait on more than its data
  // (the near-misses wait for the diver they are read for).
  await settleMap(tester);
  return points;
}
