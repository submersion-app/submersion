import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/contour_label_path.dart';
import 'package:submersion/features/bathymetry/domain/depth_lattice.dart';
import 'package:submersion/features/bathymetry/presentation/bathymetry_overlay_image.dart';
import 'package:submersion/features/bathymetry/presentation/bathymetry_overlay_providers.dart';
import 'package:submersion/features/bathymetry/presentation/depth_contours_layer.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';

/// A 1x1 transparent PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

void main() {
  late Map<MapDepthSquare, Completer<BathymetryOverlayData?>> requests;
  late MapController controller;
  late MockSettingsNotifier settings;

  int pending() => requests.values.where((c) => !c.isCompleted).length;

  void completeAll() {
    for (final entry in requests.entries) {
      if (!entry.value.isCompleted) {
        entry.value.complete(
          BathymetryOverlayData(pngBytes: _png, bounds: entry.key.clip),
        );
      }
    }
  }

  /// Completes every request, round after round, until none is left.
  Future<void> loadAll(WidgetTester tester) async {
    for (var round = 0; round < 10; round++) {
      completeAll();
      await tester.pump();
      await tester.pump();
      if (pending() == 0) return;
    }
  }

  Future<void> pumpLayer(WidgetTester tester, {bool on = true}) async {
    requests = {};
    controller = MapController();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final notifier = settings = MockSettingsNotifier(
      const AppSettings().copyWith(
        seascapeAppearance: SeascapeAppearance(mapDepthOverlay: on),
      ),
    );
    await tester.pumpWidget(
      testApp(
        overrides: [
          settingsProvider.overrideWith((ref) => notifier),
          mapDepthSquareProvider.overrideWith(
            (ref, square) => (requests[square] = Completer()).future,
          ),
        ],
        child: FlutterMap(
          mapController: controller,
          options: const MapOptions(
            initialCenter: LatLng(25.05, -80.37),
            initialZoom: 12,
          ),
          children: const [DepthContoursLayer()],
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('switched off, it asks for nothing and draws nothing', (
    tester,
  ) async {
    await pumpLayer(tester, on: false);
    expect(requests, isEmpty);
    expect(find.byType(OverlayImageLayer), findsNothing);
  });

  testWidgets('never has more than four squares loading at once', (
    tester,
  ) async {
    await pumpLayer(tester);
    expect(pending(), kDepthMaxInFlight);

    var rounds = 0;
    while (pending() > 0 && rounds++ < 10) {
      completeAll();
      await tester.pump();
      await tester.pump();
      expect(pending(), lessThanOrEqualTo(kDepthMaxInFlight));
    }
    // A wide desktop view at zoom 12 is capped at 16 squares.
    expect(requests, hasLength(kDepthMaxSquares));
  });

  testWidgets('switched back on, it still loads four squares at a time', (
    tester,
  ) async {
    await pumpLayer(tester);
    await loadAll(tester);
    expect(requests, hasLength(kDepthMaxSquares));

    await settings.setSeascapeAppearance(
      const SeascapeAppearance(mapDepthOverlay: false),
    );
    await tester.pump();
    await tester.pump();
    await settings.setSeascapeAppearance(
      const SeascapeAppearance(mapDepthOverlay: true),
    );
    await tester.pump();
    await tester.pump();

    // The squares were disposed while it was off, so they load afresh,
    // and not all sixteen at once.
    expect(pending(), kDepthMaxInFlight);
  });

  testWidgets('a camera back where it was cancels the pending move', (
    tester,
  ) async {
    await pumpLayer(tester);
    await loadAll(tester);
    final before = {...requests.keys};

    controller.move(const LatLng(25.30, -80.10), 13);
    await tester.pump();
    controller.move(const LatLng(25.05, -80.37), 12);
    await tester.pump();
    await tester.pump(kDepthSettleDelay * 2);
    await tester.pump();

    // Nothing was asked for the view it passed through.
    expect(requests.keys.toSet(), before);
  });

  testWidgets('draws each finished square on its own tile', (tester) async {
    await pumpLayer(tester);
    await loadAll(tester);
    final layer = tester.widget<OverlayImageLayer>(
      find.byType(OverlayImageLayer),
    );
    final drawn = {
      for (final o in layer.overlayImages) (o as OverlayImage).bounds,
    };
    expect(drawn, {for (final s in requests.keys) s.clip});
  });

  testWidgets('asks for new squares only once the map stops moving', (
    tester,
  ) async {
    await pumpLayer(tester);
    await loadAll(tester);
    final before = requests.length;

    controller.move(const LatLng(25.30, -80.10), 13);
    await tester.pump(); // the frame that sees the new camera
    await tester.pump(const Duration(milliseconds: 100));
    expect(requests.length, before);

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(requests.length, greaterThan(before));
  });

  testWidgets('squares already drawn stay drawn while new ones load', (
    tester,
  ) async {
    await pumpLayer(tester);
    await loadAll(tester);
    final drawnBefore = {
      for (final o
          in tester
              .widget<OverlayImageLayer>(find.byType(OverlayImageLayer))
              .overlayImages)
        (o as OverlayImage).bounds,
    };

    // A small pan east: most squares stay in view, a new column enters.
    controller.move(const LatLng(25.05, -80.30), 12);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(pending(), greaterThan(0), reason: 'new squares are loading');

    final view = depthSquaresForView(
      visible: controller.camera.visibleBounds,
      center: controller.camera.center,
      zoom: controller.camera.zoom,
    );
    final stillInView = {
      for (final s in view)
        if (drawnBefore.contains(s.clip)) s.clip,
    };
    final drawnNow = {
      for (final o
          in tester
              .widget<OverlayImageLayer>(find.byType(OverlayImageLayer))
              .overlayImages)
        (o as OverlayImage).bounds,
    };
    expect(stillInView, isNotEmpty);
    expect(drawnNow, containsAll(stillInView));
  });

  testWidgets('squares keep their picture while they render again', (
    tester,
  ) async {
    // The real render path: a unit change makes every square render again.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 400);
    addTearDown(tester.view.reset);
    final notifier = MockSettingsNotifier(
      const AppSettings().copyWith(
        seascapeAppearance: const SeascapeAppearance(mapDepthOverlay: true),
      ),
    );
    final grid = BathymetryGrid(
      originLat: 24.9,
      originLon: -80.5,
      cellSizeLatDeg: 0.01,
      cellSizeLonDeg: 0.01,
      rows: 40,
      cols: 40,
      depthsMeters: List.filled(1600, 12.0),
      sourceId: 'test',
      resolutionMeters: 1000,
      fetchedAt: DateTime.utc(2026, 12, 4),
    );
    await tester.pumpWidget(
      testApp(
        overrides: [
          settingsProvider.overrideWith((ref) => notifier),
          mapBathymetryGridProvider.overrideWith((ref, cell) async => grid),
        ],
        child: const FlutterMap(
          options: MapOptions(
            initialCenter: LatLng(25.05, -80.37),
            initialZoom: 13,
          ),
          children: [DepthContoursLayer()],
        ),
      ),
    );
    int drawn() => tester
        .widget<OverlayImageLayer>(find.byType(OverlayImageLayer))
        .overlayImages
        .length;
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    final before = drawn();
    expect(before, greaterThan(0));

    await notifier.setDepthUnit(DepthUnit.feet);
    await tester.pump();

    expect(drawn(), before, reason: 'no blank frame while re-rendering');
  });

  testWidgets('zoomed out past 12, it draws nothing', (tester) async {
    await pumpLayer(tester);
    await loadAll(tester);
    controller.move(const LatLng(25.05, -80.37), 10);
    await tester.pump(); // the frame that sees the new camera
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    final layers = tester.widgetList<OverlayImageLayer>(
      find.byType(OverlayImageLayer),
    );
    expect(layers.every((l) => l.overlayImages.isEmpty), isTrue);
  });

  testWidgets('writes the depths of the squares it shows', (tester) async {
    await pumpLayer(tester);
    for (var round = 0; round < 10 && pending() > 0; round++) {
      for (final entry in requests.entries) {
        if (entry.value.isCompleted) continue;
        entry.value.complete(
          BathymetryOverlayData(
            pngBytes: _png,
            bounds: entry.key.clip,
            labelPaths: const [
              ContourLabelPath(
                points: [LatLng(25.05, -80.45), LatLng(25.05, -80.29)],
                label: '15 m',
                isMajor: false,
              ),
            ],
          ),
        );
      }
      await tester.pump();
      await tester.pump();
    }
    expect(find.text('15 m'), findsWidgets);
  });
}
