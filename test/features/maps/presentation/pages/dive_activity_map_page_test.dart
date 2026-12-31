import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/maps/domain/entities/heat_map_point.dart';
import 'package:submersion/features/maps/presentation/pages/dive_activity_map_page.dart';
import 'package:submersion/features/maps/presentation/providers/heat_map_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/my_location_button.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';

import '../../../../helpers/map_credits_clearance.dart';
import '../../../../helpers/mock_providers.dart';

/// Serves a fixed page of dives to the list pane, which the desktop layout
/// shows beside the map.
class _FixedPaginatedNotifier
    extends StateNotifier<AsyncValue<PaginatedDiveListState>>
    implements PaginatedDiveListNotifier {
  _FixedPaginatedNotifier(List<DiveSummary> dives)
    : super(
        AsyncValue.data(PaginatedDiveListState(dives: dives, hasMore: false)),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// Two sites a kilometre apart that cluster at any overview zoom, and one far
// to the south on the same meridian. Stacked north to south, the fitted
// markers sit mid-width, clear of the floating action button.
const _reefA = DiveSite(
  id: 'reef-a',
  name: 'Reef A',
  location: GeoPoint(12.34, 98.76),
);
const _reefB = DiveSite(
  id: 'reef-b',
  name: 'Reef B',
  location: GeoPoint(12.35, 98.77),
);
const _farReef = DiveSite(
  id: 'far',
  name: 'Far Reef',
  location: GeoPoint(-20.0, 98.0),
);

Dive _diveAt(DiveSite site) =>
    createTestDiveWithBottomTime(id: 'dive-${site.id}').copyWith(site: site);

/// Pumps the page on a [width] by [height] surface: below 1100 wide the map
/// fills it, from 1100 up the list pane sits beside the map.
Future<void> _pumpPage(
  WidgetTester tester, {
  required List<DiveSite> sites,
  double width = 600,
  double height = 900,
  bool sitesPending = false,
  Locale? locale,
  AppSettings? settings,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(width, height);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final dives = [for (final site in sites) _diveAt(site)];
  final base = await getBaseOverrides(
    settingsNotifier: settings == null ? null : MockSettingsNotifier(settings),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...base,
        sitesWithCountsProvider.overrideWith(
          (ref) => sitesPending
              ? Completer<List<SiteWithDiveCount>>().future
              : Future.value([
                  for (final site in sites)
                    SiteWithDiveCount(site: site, diveCount: 1),
                ]),
        ),
        sortedFilteredDivesProvider.overrideWithValue(AsyncValue.data(dives)),
        paginatedDiveListProvider.overrideWith(
          (ref) =>
              _FixedPaginatedNotifier(dives.map(DiveSummary.fromDive).toList()),
        ),
        diveActivityHeatMapProvider.overrideWithValue(
          const AsyncValue<List<HeatMapPoint>>.data(<HeatMapPoint>[]),
        ),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const DiveActivityMapPage(),
      ),
    ),
  );
  // Avoid pumpAndSettle: the FlutterMap tile layer animates indefinitely.
  // The sites load asynchronously, so the map mounts on the second pump and
  // the cluster layer's own zoom-in only runs on the third. A cluster ignores
  // taps until that finishes.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
}

MapCamera _camera(WidgetTester tester) =>
    tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.camera;

Finder _siteMarker(String name) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == 'Dive site: $name',
);

void _expectCamera(
  WidgetTester tester, {
  required double lat,
  required double lng,
  required double zoom,
  double tolerance = 1e-6,
}) {
  final camera = _camera(tester);
  expect(camera.center.latitude, closeTo(lat, tolerance));
  expect(camera.center.longitude, closeTo(lng, tolerance));
  expect(camera.zoom, closeTo(zoom, 1e-6));
}

void main() {
  testWidgets('renders the DiveActivityMapPage FlutterMap with a site', (
    tester,
  ) async {
    // Phone-sized surface keeps MapListScaffold in mobile mode, which renders
    // only the map pane (no list pane providers to mock).
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(600, 900);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const site = DiveSite(
      id: 'site-1',
      name: 'Blue Hole',
      location: GeoPoint(12.34, 98.76),
    );
    // A second site at the SAME location reliably clusters with the first
    // (distance 0 < radius), exercising the MarkerClusterLayer cluster builder.
    const site2 = DiveSite(
      id: 'site-2',
      name: 'Blue Hole Annex',
      location: GeoPoint(12.34, 98.76),
    );
    final dive = createTestDiveWithBottomTime(
      id: 'dive-1',
    ).copyWith(site: site);
    final dive2 = createTestDiveWithBottomTime(
      id: 'dive-2',
    ).copyWith(site: site2);

    final base = await getBaseOverrides();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...base,
          sitesWithCountsProvider.overrideWith(
            (ref) async => [
              const SiteWithDiveCount(site: site, diveCount: 3),
              const SiteWithDiveCount(site: site2, diveCount: 1),
            ],
          ),
          sortedFilteredDivesProvider.overrideWithValue(
            AsyncValue.data([dive, dive2]),
          ),
          diveActivityHeatMapProvider.overrideWithValue(
            const AsyncValue<List<HeatMapPoint>>.data(<HeatMapPoint>[]),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DiveActivityMapPage(),
        ),
      ),
    );

    // Avoid pumpAndSettle: the FlutterMap tile layer animates indefinitely.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(FlutterMap), findsWidgets);
    // Pumped as the only page, as on a nav shortcut (#2936): no back arrow
    // to a section the diver never came from.
    expect(find.byIcon(Icons.arrow_back), findsNothing);
  });

  group('camera moves', () {
    testWidgets('tapping a dive in the list pane eases to its site', (
      tester,
    ) async {
      await _pumpPage(tester, sites: [_reefA, _farReef], width: 1400);
      // Opens framed on both sites, wider than the zoom a tap eases to.
      expect(_camera(tester).zoom, lessThan(10));

      await tester.tap(find.text('Far Reef').first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 1));

      _expectCamera(tester, lat: -20.0, lng: 98.0, zoom: 12.0);
    });

    testWidgets('fit-all action frames every site again', (tester) async {
      await _pumpPage(tester, sites: [_reefA, _farReef]);
      final opening = _camera(tester);

      tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!
          .move(const LatLng(45.0, -30.0), 7.0);
      await tester.pump();
      expect(_camera(tester).center.latitude, closeTo(45.0, 1e-6));

      await tester.tap(find.byIcon(kFitAllIcon));
      await tester.pump();

      // Back to the framing the page opened with, which shows both sites.
      _expectCamera(
        tester,
        lat: opening.center.latitude,
        lng: opening.center.longitude,
        zoom: opening.zoom,
      );
      for (final site in [_reefA, _farReef]) {
        final point = LatLng(site.location!.latitude, site.location!.longitude);
        expect(
          _camera(tester).visibleBounds.contains(point),
          isTrue,
          reason: site.name,
        );
      }
    });

    testWidgets('tapping a cluster eases in on its sites', (tester) async {
      await _pumpPage(tester, sites: [_reefA, _reefB, _farReef]);
      // Reef A and Reef B share one cluster marker counting their two dives.
      expect(_siteMarker('Reef A'), findsNothing);

      await tester.tap(find.text('2').hitTestable().first);
      // Past flutter_map's double-tap window, then through the ease.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 1));

      // The cluster's bounds are small enough that the fit stops at the
      // animator's maxZoom, centred between the two sites.
      _expectCamera(
        tester,
        lat: 12.345,
        lng: 98.765,
        zoom: 14.0,
        tolerance: 1e-3,
      );
    });

    testWidgets('tapping a site marker eases to it', (tester) async {
      await _pumpPage(tester, sites: [_reefA, _farReef]);

      await tester.tap(_siteMarker('Far Reef'));
      // Past flutter_map's double-tap window, then through the ease.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 1));

      _expectCamera(tester, lat: -20.0, lng: 98.0, zoom: 12.0);
    });
  });

  group('leaving the map returns to the list that opened it (#3292)', () {
    /// A dive list pushed over another page (a site's dives, say), with the
    /// activity map pushed on top of it, as its map icon does on phones.
    Future<GoRouter> pumpPushed(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(600, 900);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final router = GoRouter(
        initialLocation: '/root',
        routes: [
          GoRoute(
            path: '/root',
            builder: (_, _) => const Scaffold(body: Text('ROOT')),
          ),
          GoRoute(
            path: '/dives',
            builder: (_, _) => const Scaffold(body: Text('PUSHED LIST')),
            routes: [
              GoRoute(
                path: 'activity',
                builder: (_, _) => const DiveActivityMapPage(),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      final dives = [_diveAt(_reefA)];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...await getBaseOverrides(),
            sitesWithCountsProvider.overrideWith(
              (ref) async => [
                const SiteWithDiveCount(site: _reefA, diveCount: 1),
              ],
            ),
            sortedFilteredDivesProvider.overrideWithValue(
              AsyncValue.data(dives),
            ),
            paginatedDiveListProvider.overrideWith(
              (ref) => _FixedPaginatedNotifier(
                dives.map(DiveSummary.fromDive).toList(),
              ),
            ),
            diveActivityHeatMapProvider.overrideWithValue(
              const AsyncValue<List<HeatMapPoint>>.data(<HeatMapPoint>[]),
            ),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      router.push('/dives');
      await tester.pump();
      router.push('/dives/activity');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      return router;
    }

    for (final control in ['Back', 'List View']) {
      testWidgets('$control keeps the page under the list', (tester) async {
        final router = await pumpPushed(tester);

        await tester.tap(find.byTooltip(control));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        expect(find.text('PUSHED LIST'), findsOneWidget);
        expect(router.canPop(), isTrue, reason: '$control must not go()');
      });
    }
  });

  group('Show my location (#4808)', () {
    testWidgets('sits in the app bar once the map is up', (tester) async {
      await _pumpPage(tester, sites: const [_reefA]);

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(MyLocationButton),
        ),
        findsOneWidget,
      );
    });

    testWidgets('is left out while the sites load and no map is drawn', (
      tester,
    ) async {
      // A fix found now would have no map to move.
      await _pumpPage(tester, sites: const [_reefA], sitesPending: true);

      expect(find.byType(FlutterMap), findsNothing);
      expect(find.byType(MyLocationButton), findsNothing);
    });
  });

  group('the map credits open clear of the Log Dive button', () {
    for (final MapEntry(key: name, value: size)
        in kMapCreditsViewports.entries) {
      for (final locale in const [Locale('en'), Locale('ar')]) {
        testWidgets('$name, ${locale.languageCode}', (tester) async {
          await _pumpPage(
            tester,
            sites: const [_reefA, _farReef],
            width: size.width,
            height: size.height,
            locale: locale,
            // Every credit line the map can show.
            settings: const AppSettings(mapNoaaCharts: true, mapSeamarks: true),
          );
          await expectMapCreditsClearOfFab(tester);
        });
      }
    }
  });
}
