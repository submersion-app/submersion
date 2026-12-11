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

Widget _app(
  List<Override> overrides,
  List<OutingSite> sites,
  Size size, {
  VoidCallback? onTap,
}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Center(
        child: SizedBox.fromSize(
          size: size,
          child: OutingSitesMap(sites: sites, onTap: onTap),
        ),
      ),
    ),
  ),
);

Future<void> _pumpMap(
  WidgetTester tester,
  List<OutingSite> sites, {
  Size size = _mapSize,
  VoidCallback? onTap,
}) async {
  final overrides = await getBaseOverrides();
  await tester.pumpWidget(_app(overrides, sites, size, onTap: onTap));
}

MapCamera _camera(WidgetTester tester) =>
    MapCamera.of(tester.element(find.byType(MarkerLayer)));

/// Where [site] is drawn on the map, in the world copy nearest the middle,
/// as the marker layer draws it.
Offset _onScreen(MapCamera camera, OutingSite site) {
  final p = camera.latLngToScreenOffset(LatLng(site.latitude, site.longitude));
  final world = camera.getWorldWidthAtZoom();
  final middle = camera.nonRotatedSize.width / 2;
  return Offset(p.dx - world * ((p.dx - middle) / world).round(), p.dy);
}

/// Every pin inside the map, clear of [OutingSitesMap.sitesPadding].
void _expectPinsFramed(MapCamera camera, List<OutingSite> sites) {
  const pad = OutingSitesMap.sitesPadding;
  final size = camera.nonRotatedSize;
  for (final s in sites) {
    final p = _onScreen(camera, s);
    expect(
      p.dx,
      inInclusiveRange(pad.left - 0.5, size.width - pad.right + 0.5),
      reason: '$s across',
    );
    expect(
      p.dy,
      inInclusiveRange(pad.top - 0.5, size.height - pad.bottom + 0.5),
      reason: '$s down',
    );
  }
}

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
    _expectPinsFramed(camera, lakeSites);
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

    await tester.pumpWidget(_app(overrides, lakeSites, Size.zero));
    expect(find.byType(FlutterMap), findsNothing);

    await tester.pumpWidget(_app(overrides, lakeSites, _mapSize));
    final first = _camera(tester);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(first.zoom, lessThan(OutingSitesMap.singleSiteZoom));
    expect(_camera(tester).center, first.center);
    expect(_camera(tester).zoom, first.zoom);
  });

  testWidgets('every tile layer shows its tiles at once, without a fade', (
    tester,
  ) async {
    await _pumpMap(tester, lakeSites);

    final layers = tester.widgetList<TileLayer>(find.byType(TileLayer));
    expect(layers, isNotEmpty);
    for (final layer in layers) {
      expect(layer.tileDisplay, const TileDisplay.instantaneous());
    }
  });

  // flutter_map's default keyboard options autofocus the map and pan it
  // with the arrow keys whatever the interaction flags say, which would
  // move a camera that must never move.
  testWidgets('the keyboard cannot move the map', (tester) async {
    await _pumpMap(tester, lakeSites);

    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(
      map.options.interactionOptions.keyboardOptions,
      const KeyboardOptions.disabled(),
    );
  });

  testWidgets('a tap on the map is passed on', (tester) async {
    var taps = 0;
    await _pumpMap(tester, lakeSites, onTap: () => taps++);

    await tester.tap(find.byType(OutingSitesMap));
    await tester.pump(const Duration(milliseconds: 500));

    expect(taps, 1);
  });

  group('a size change', () {
    // East to west, so the width decides the framing.
    const lineSites = <OutingSite>[
      (latitude: 47.0, longitude: 8.0),
      (latitude: 47.0, longitude: 9.0),
    ];

    testWidgets('that leaves the pins framed keeps the same map', (
      tester,
    ) async {
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(_app(overrides, lineSites, _mapSize));
      final before = tester.state(find.byType(FlutterMap));
      final camera = _camera(tester);

      await tester.pumpWidget(_app(overrides, lineSites, const Size(316, 180)));

      expect(tester.state(find.byType(FlutterMap)), same(before));
      expect(_camera(tester).zoom, camera.zoom);
      expect(_camera(tester).center, camera.center);
    });

    testWidgets('that pushes the pins out frames them again', (tester) async {
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(_app(overrides, lineSites, _mapSize));
      final before = tester.state(find.byType(FlutterMap));

      const narrow = Size(200, 180);
      await tester.pumpWidget(_app(overrides, lineSites, narrow));

      expect(tester.state(find.byType(FlutterMap)), isNot(same(before)));
      _expectPinsFramed(_camera(tester), lineSites);
    });

    testWidgets('that leaves room to zoom in frames the sites closer', (
      tester,
    ) async {
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(_app(overrides, lineSites, const Size(200, 180)));
      final narrowZoom = _camera(tester).zoom;

      await tester.pumpWidget(_app(overrides, lineSites, const Size(400, 300)));

      expect(_camera(tester).zoom, greaterThan(narrowZoom + 0.25));
      _expectPinsFramed(_camera(tester), lineSites);
    });
  });

  // Taveuni straddles the 180th meridian: a plain bounds from -180 to 180
  // would frame the whole world.
  testWidgets('sites either side of the 180th meridian are framed close, '
      'across it', (tester) async {
    const fiji = <OutingSite>[
      (latitude: -16.78, longitude: -179.97),
      (latitude: -16.83, longitude: 179.95),
    ];
    await _pumpMap(tester, fiji);
    final camera = _camera(tester);

    expect(camera.zoom, greaterThan(8));
    _expectPinsFramed(camera, fiji);
  });

  testWidgets('a map smaller than the padding still frames the sites, not '
      'the world', (tester) async {
    const small = Size(160, 60);
    await _pumpMap(tester, lakeSites, size: small);
    final camera = _camera(tester);

    expect(camera.zoom, greaterThan(6));
    for (final s in lakeSites) {
      final p = _onScreen(camera, s);
      expect(p.dx, inInclusiveRange(0, small.width));
      expect(p.dy, inInclusiveRange(0, small.height));
    }
  });
}
