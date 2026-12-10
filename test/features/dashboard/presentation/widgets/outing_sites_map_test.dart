import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/domain/home_outings.dart';
import 'package:submersion/features/dashboard/presentation/widgets/outing_sites_map.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

const _mapSize = Size(320, 180);

Future<void> _pumpMap(WidgetTester tester, List<OutingSite> sites) async {
  final overrides = await getBaseOverrides();
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox.fromSize(
              size: _mapSize,
              child: OutingSitesMap(sites: sites),
            ),
          ),
        ),
      ),
    ),
  );
}

MapCamera _camera(WidgetTester tester) =>
    MapCamera.of(tester.element(find.byType(MarkerLayer)));

void main() {
  const lakeSites = <OutingSite>[
    (latitude: 47.05, longitude: 8.30),
    (latitude: 47.20, longitude: 8.55),
    (latitude: 46.95, longitude: 8.40),
  ];

  // The map shows its tiles at once, without a fade. When a tile comes
  // straight from the image cache (a postcard swiped away and back),
  // flutter_map prunes at once against the camera of the layer's last
  // build. A camera that moved after the first frame (a fit to the sites)
  // made it discard the tiles it had just loaded, and a still map never
  // asks for them again (issue #5442). So the camera must never move.
  testWidgets('several sites: the first frame already shows the framed '
      'camera, and it never moves', (tester) async {
    await _pumpMap(tester, lakeSites);
    final first = _camera(tester);

    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final settled = _camera(tester);

    expect(settled.center, first.center);
    expect(settled.zoom, first.zoom);
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.initialCameraFit, isNull);
  });

  testWidgets('several sites: every pin is on the map, clear of the fade '
      'at the bottom', (tester) async {
    await _pumpMap(tester, lakeSites);
    final camera = _camera(tester);

    expect(camera.zoom, lessThan(OutingSitesMap.singleSiteZoom));
    for (final s in lakeSites) {
      final p = camera.latLngToScreenOffset(LatLng(s.latitude, s.longitude));
      expect(p.dx, inInclusiveRange(36 - 0.5, _mapSize.width - 36 + 0.5));
      expect(p.dy, inInclusiveRange(30 - 0.5, _mapSize.height - 52 + 0.5));
    }
  });

  testWidgets('sites close together are shown no closer than a single site', (
    tester,
  ) async {
    await _pumpMap(tester, const [
      (latitude: 47.0500, longitude: 8.3000),
      (latitude: 47.0501, longitude: 8.3001),
    ]);

    expect(_camera(tester).zoom, OutingSitesMap.singleSiteZoom);
  });

  testWidgets('one site: centred at the single-site zoom', (tester) async {
    await _pumpMap(tester, const [(latitude: 47.05, longitude: 8.30)]);
    final camera = _camera(tester);

    expect(camera.center, const LatLng(47.05, 8.30));
    expect(camera.zoom, OutingSitesMap.singleSiteZoom);
  });

  testWidgets('no map while there is no size; once there is one, the map '
      'starts framed', (tester) async {
    final overrides = await getBaseOverrides();
    Widget app(Size size) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox.fromSize(
              size: size,
              child: const OutingSitesMap(sites: lakeSites),
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(app(Size.zero));
    expect(find.byType(FlutterMap), findsNothing);

    await tester.pumpWidget(app(_mapSize));
    final first = _camera(tester);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(first.zoom, lessThan(OutingSitesMap.singleSiteZoom));
    expect(_camera(tester).center, first.center);
    expect(_camera(tester).zoom, first.zoom);
  });

  testWidgets('tiles show at once, without a fade', (tester) async {
    await _pumpMap(tester, lakeSites);

    final layer = tester.widget<TileLayer>(find.byType(TileLayer));
    expect(layer.tileDisplay, const TileDisplay.instantaneous());
  });
}
