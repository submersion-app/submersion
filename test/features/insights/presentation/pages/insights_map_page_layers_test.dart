import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/gps_log/domain/entities/gps_track.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_track_map_providers.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/insights/domain/map/map_chamber_records.dart';
import 'package:submersion/features/insights/domain/map/map_life_records.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/domain/map/map_safety_records.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_panel.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/map/site_map_card.dart';
import 'package:submersion/features/insights/presentation/pages/insights_map_page.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_life_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_record_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_route_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_safety_providers.dart';
import 'package:submersion/features/safety/domain/entities/emergency_info.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/media/data/services/media_serving_recorder.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/media_provenance_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_serving_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_hosts.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// One place every layer has something at: the site, and marks of the
/// layers that share a site's position.
const _home = LatLng(12.08, -68.28);
const _away = LatLng(12.6, -68.9);
final _date = DateTime.utc(2025, 3, 10, 9);

/// Names long enough to overflow a card that does not cut them.
const _longChamber =
    'Hyperbaric and Diving Medicine Unit, Queen Elizabeth Hospital, '
    'Martindales Road, St. Michael';
const _longCentre =
    'Buddy Dive Resort and Technical Diving Training Centre, Kralendijk';

SiteMapAggregate _site(String id, LatLng at) => SiteMapAggregate(
  siteId: id,
  name: 'Site $id',
  latitude: at.latitude,
  longitude: at.longitude,
  values: const SiteMapValues(diveCount: 4, runtimeSeconds: 600),
);

MapPhotoSpot _spot(LatLng at, int count) => MapPhotoSpot(
  position: at,
  count: count,
  first: _date,
  last: _date,
  diveIds: const {'d1'},
  sampleIds: const [],
);

void main() {
  setUp(() async {
    await setUpTestDatabase();
    serveFakeHost('tile.openstreetmap.org');
  });
  tearDown(tearDownTestDatabase);

  final l10n = lookupAppLocalizations(const Locale('en'));

  /// Small fixtures for every layer. [sites] and [fixes] and [photos] can
  /// be replaced for the tests that need a particular arrangement.
  Future<List<Object>> overrides({
    List<SiteMapAggregate>? sites,
    List<MapDiveFix>? fixes,
    List<MapPhotoSpot>? photos,
    List<MapRecordEntry>? records,
    Map<String, Map<String, int>> categoryCounts = const {},
    Future<List<GpsTrackPoint>> Function()? geometry,
  }) async => [
    ...await getBaseOverrides(),
    siteMapAggregatesProvider.overrideWith(
      (ref) async => sites ?? [_site('a', _home)],
    ),
    offMapDiveIdsProvider.overrideWith((ref) async => const []),
    siteJourneyPairsProvider.overrideWith((ref) async => const []),
    siteMapCategoryCountsProvider.overrideWith(
      (ref, c) async => categoryCounts,
    ),
    mapDiveFixesProvider.overrideWith(
      (ref) async => MapDiveFixes(
        fixes ??
            [
              MapDiveFix(
                diveId: 'd1',
                date: _date,
                entry: const LatLng(12.3, -68.5),
              ),
            ],
        10,
      ),
    ),
    mapRecordEntriesProvider.overrideWith(
      (ref) async =>
          records ??
          [
            MapRecordEntry(
              kind: MapRecordKind.deepest,
              diveId: 'd1',
              date: _date,
              siteName: 'Site a',
              position: _home,
              value: 40,
            ),
          ],
    ),
    mapPlannedSitesProvider.overrideWith(
      (ref) async => MapPlannedSites([
        MapPlannedSite(
          siteId: 'a',
          name: 'Site a',
          position: _home,
          count: 2,
          next: _date,
        ),
      ], 0),
    ),
    mapTracksProvider.overrideWith(
      (ref) async =>
          MapTracks([MapTrackRef(id: 'g1', start: _date, end: _date)], 1),
    ),
    gpsTrackGeometryProvider.overrideWith(
      (ref, key) =>
          geometry?.call() ??
          Future.value(const [
            GpsTrackPoint(timestamp: 0, latitude: 12.4, longitude: -68.6),
            GpsTrackPoint(timestamp: 1, latitude: 12.41, longitude: -68.61),
          ]),
    ),
    mapRoutesProvider.overrideWith(
      (ref) async => MapRoutes(
        [
          MapRouteRef(
            id: 'n1',
            start: _date,
            anchor: const LatLng(12.2, -68.4),
          ),
        ],
        1,
        0,
      ),
    ),
    mapRouteLinesProvider.overrideWith(
      (ref) => const {
        'n1': [LatLng(12.2, -68.4), LatLng(12.2005, -68.4005)],
      },
    ),
    mapTripsProvider.overrideWith(
      (ref) async => const MapTrips([
        MapTrip(
          id: 't1',
          name: 'Bonaire',
          type: TripType.resort,
          divesInScope: 4,
          sitePoints: [LatLng(12.5, -68.7)],
          routeStops: [],
        ),
      ], 0),
    ),
    mapSightedSpeciesProvider.overrideWith(
      (ref) async => const [
        MapSpeciesCount(speciesId: 's1', name: 'Tarpon', sightings: 3),
      ],
    ),
    mapSightingsProvider.overrideWith(
      (ref) async => const MapSightings([
        MapSightingSite(
          siteId: 'a',
          name: 'Site a',
          position: _home,
          sightings: 3,
          dives: 2,
          top: [MapSpeciesCount(speciesId: 's1', name: 'Tarpon', sightings: 3)],
          speciesCount: 1,
        ),
      ], 0),
    ),
    mapPhotosProvider.overrideWith(
      (ref) async => MapPhotos(photos ?? [_spot(_home, 7)], 0),
    ),
    mapPhotoSpotItemsProvider.overrideWith(
      (ref, key) async => const <MediaItem>[],
    ),
    mapIncidentsProvider.overrideWith(
      (ref) async => groupIncidentSites([
        MapIncident(
          id: 'i1',
          occurredAt: _date,
          category: IncidentCategory.buoyancy,
          severity: IncidentSeverity.moderate,
          diveId: 'd1',
          siteId: 'a',
          siteName: 'Site a',
          position: _home,
        ),
      ]),
    ),
    mapSafetyFindingsProvider.overrideWith(
      (ref) async => const MapSafetyFindings(
        sites: [
          MapFindingSite(
            siteId: 'a',
            name: 'Site a',
            position: _home,
            counts: [MapFindingCount('rapidAscent', SafetySeverity.caution, 2)],
            dives: 2,
            divesAboveInfo: 2,
          ),
        ],
        unplacedDives: 0,
        unplacedDivesAboveInfo: 0,
        unreviewedDives: 0,
      ),
    ),
    mapDiveCentresProvider.overrideWith(
      (ref) async => MapDiveCentres(
        centres: [
          MapDiveCentre(
            id: 'c1',
            name: _longCentre,
            position: const LatLng(12.15, -68.27),
            dives: 4,
            firstDive: _date,
            lastDive: _date,
            fills: 3,
            fillsByMix: const {MapFillMix.nitrox: 2, MapFillMix.air: 1},
          ),
        ],
        noPosition: 0,
        fillsNoCentre: 0,
        hasPassportFills: false,
      ),
    ),
    mapChambersProvider.overrideWith(
      (ref) async => const MapChambers(
        chambers: [
          MapChamber(
            chamber: EmergencyChamber(
              id: 'ch1',
              name: _longChamber,
              country: 'Barbados',
              city: 'Bridgetown',
              phone: '+1 246 000 0000',
              latitude: 12.3,
              longitude: -68.6,
              capability: ChamberCapability.divingEmergency,
              availability: ChamberAvailability.h24,
              isBuiltIn: true,
            ),
            position: LatLng(12.3, -68.6),
            treatsDivers: true,
            nearestSite: MapSitePoint(
              siteId: 'a',
              name: 'Site a',
              position: _home,
            ),
            nearestSiteMeters: 42000,
          ),
        ],
        noPosition: 0,
        sitesBeyond: 0,
        siteCount: 1,
      ),
    ),
    mapWishesProvider.overrideWith(
      (ref) async => const MapWishes([
        MapWishSite(
          siteId: 'a',
          name: 'Site a',
          position: _home,
          trips: [MapWishTrip(tripId: 't1', name: 'Bonaire')],
        ),
      ], 0),
    ),
    mapUndivedSitesProvider.overrideWith(
      (ref) async => const [
        MapUndivedSite(
          siteId: 'u1',
          name: 'Site u1',
          position: LatLng(12.7, -68.4),
        ),
      ],
    ),
    mapLandmarksProvider.overrideWith(
      (ref) async => const [
        MapLandmark(
          id: 'f1',
          siteId: 'a',
          siteName: 'Site a',
          typeName: 'wreck',
          position: LatLng(12.0805, -68.2805),
        ),
      ],
    ),
    mediaStoreAttachedProvider.overrideWith((ref) async => true),
    mediaQueueFactsProvider.overrideWith((ref, id) => Stream.value(null)),
    mediaStoreIdentityProvider.overrideWith((ref) async => null),
    currentDeviceIdProvider.overrideWith((ref) async => 'dev-a'),
    mediaServingRecorderProvider.overrideWithValue(MediaServingRecorder()),
  ];

  Future<void> settle(WidgetTester tester) async {
    // Never pumpAndSettle: the map's tile layer animates indefinitely.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<ProviderContainer> pumpAt(
    WidgetTester tester,
    Size size, {
    Set<String>? enabled,
    List<SiteMapAggregate>? sites,
    List<MapDiveFix>? fixes,
    List<MapPhotoSpot>? photos,
    List<MapRecordEntry>? records,
    Map<String, Map<String, int>> categoryCounts = const {},
    bool embedded = true,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: locale,
        overrides: [
          ...await overrides(
            sites: sites,
            fixes: fixes,
            photos: photos,
            records: records,
            categoryCounts: categoryCounts,
          ),
          if (enabled != null)
            enabledInsightsMapLayersProvider.overrideWith((ref) => enabled),
        ],
        child: embedded
            ? const Scaffold(body: InsightsMapPage(embedded: true))
            : const InsightsMapPage(),
      ),
    );
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(InsightsMapPage)),
    );
  }

  MapController controllerOf(WidgetTester tester) =>
      tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;

  const desktop = Size(1400, 900);
  const tall = Size(1400, 2200);
  const phone = Size(390, 844);

  testWidgets('the panel lists four sections with their layers in '
      'order', (tester) async {
    await pumpAt(tester, tall);
    final panel = find.byType(InsightsMapPanel);
    double top(Finder f) => tester.getTopLeft(f).dy;
    Finder inPanel(String text) =>
        find.descendant(of: panel, matching: find.text(text));

    final rows = [
      for (final layer in kInsightsMapLayers)
        top(find.byKey(ValueKey('insights_map_layer_${layer.id}'))),
    ];
    expect(rows, hasLength(20));
    expect(rows, orderedEquals([...rows]..sort()));

    final yourDives = top(inPanel('Your dives'));
    final tracks = top(inPanel('Tracks and trips'));
    final life = top(inPanel('Life and photos'));
    final places = top(inPanel('Places'));
    // Each heading sits above its first layer and below the section before.
    expect(yourDives, lessThan(rows[0]));
    expect(tracks, inExclusiveRange(rows[7], rows[8]));
    expect(life, inExclusiveRange(rows[11], rows[12]));
    expect(places, inExclusiveRange(rows[14], rows[15]));
    // Near-misses and Safety findings close the Your dives section.
    expect(
      top(find.byKey(const ValueKey('insights_map_layer_incidents'))),
      rows[6],
    );
  });

  testWidgets('every layer adds its map layer and legend block when '
      'switched on and removes them when off', (tester) async {
    final container = await pumpAt(tester, desktop, enabled: const {});
    final layers = container.read(enabledInsightsMapLayersProvider.notifier);
    final legend = find.byKey(const ValueKey('insights_map_legend'));

    for (final layer in kInsightsMapLayers) {
      final drawn = find.byKey(ValueKey('insights_map_draw_${layer.id}'));
      expect(drawn, findsNothing, reason: '${layer.id} starts off');

      layers.state = {layer.id};
      await settle(tester);
      expect(drawn, findsOneWidget, reason: '${layer.id} draws');
      expect(
        find.descendant(of: legend, matching: find.text(layer.title(l10n))),
        findsWidgets,
        reason: '${layer.id} has a legend block',
      );

      layers.state = const {};
      await settle(tester);
      expect(drawn, findsNothing, reason: '${layer.id} is removed');
      expect(legend, findsNothing, reason: '${layer.id} legend is removed');
    }
  });

  testWidgets('a tap on a second layer\'s mark replaces the first '
      'layer\'s card', (tester) async {
    final spot = _spot(_away, 7);
    final container = await pumpAt(
      tester,
      desktop,
      enabled: const {'sites', 'photos'},
      sites: [_site('a', _home), _site('b', const LatLng(12.9, -69.2))],
      photos: [spot],
    );
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection('sites', 'a');
    await settle(tester);
    expect(find.byType(SiteMapCard), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('photo_mark_${spot.key}')));
    await settle(tester);
    expect(
      container.read(selectedMapItemProvider),
      InsightsMapSelection('photos', spot.key),
    );
    expect(find.byType(SiteMapCard), findsNothing);
    expect(find.byType(MapRecordCard), findsOneWidget);
  });

  testWidgets('switching a layer off closes its card and leaves another '
      'layer\'s card alone', (tester) async {
    final spot = _spot(_away, 7);
    final container = await pumpAt(
      tester,
      desktop,
      enabled: const {'sites', 'photos', 'sightings'},
      photos: [spot],
    );
    final layers = container.read(enabledInsightsMapLayersProvider.notifier);
    container.read(selectedMapItemProvider.notifier).state =
        InsightsMapSelection('photos', spot.key);
    await settle(tester);
    expect(find.byType(MapRecordCard), findsOneWidget);

    layers.state = const {'sites', 'photos'};
    await settle(tester);
    expect(find.byType(MapRecordCard), findsOneWidget);

    layers.state = const {'sites'};
    await settle(tester);
    expect(container.read(selectedMapItemProvider), isNull);
    expect(find.byType(MapRecordCard), findsNothing);
  });

  testWidgets('fit-all includes a non-site layer\'s points', (tester) async {
    // Far from the sites, on the same side of the date line.
    const farPhoto = LatLng(40, -20);
    await pumpAt(
      tester,
      desktop,
      enabled: const {'sites', 'photos'},
      photos: [_spot(farPhoto, 3)],
    );
    final controller = controllerOf(tester);
    // The map opened on the sites alone.
    expect(controller.camera.visibleBounds.contains(farPhoto), isFalse);

    await tester.tap(find.byTooltip('Fit All Sites'));
    await settle(tester);
    expect(controller.camera.visibleBounds.contains(farPhoto), isTrue);
    expect(controller.camera.visibleBounds.contains(_home), isTrue);
  });

  testWidgets('the empty state stays hidden when a layer has points and '
      'no site does', (tester) async {
    final container = await pumpAt(
      tester,
      desktop,
      enabled: const {'sites'},
      sites: const [],
    );
    expect(find.text('No dives on the map yet'), findsOneWidget);

    // A diver with a GPS dive computer and no sited dive: entry fixes are
    // on the map, so it is not empty.
    container.read(enabledInsightsMapLayersProvider.notifier).state = const {
      'sites',
      'entryExit',
    };
    await settle(tester);
    expect(find.text('No dives on the map yet'), findsNothing);
    expect(
      find.byKey(const ValueKey('insights_map_draw_entryExit')),
      findsOneWidget,
    );
  });

  /// Every layer that puts a mark at a site's position, all on at one site:
  /// each mark must take its own tap and open its own card.
  Future<void> tapEveryMarkAtOneSite(WidgetTester tester) async {
    final spot = _spot(_home, 7);
    final container = await pumpAt(
      tester,
      desktop,
      enabled: const {
        'sites',
        'planned',
        'sightings',
        'records',
        'photos',
        'incidents',
        'findings',
        'wishList',
      },
      photos: [spot],
    );
    controllerOf(tester).move(_home, 12);
    await settle(tester);

    Future<void> tapAndExpect(Finder mark, String layerId) async {
      container.read(selectedMapItemProvider.notifier).state = null;
      await settle(tester);
      // The first copy on screen: the layers repeat across world copies.
      final map = tester.getRect(find.byType(FlutterMap));
      final onScreen = mark
          .evaluate()
          .map((e) {
            final box = e.renderObject! as RenderBox;
            return box.localToGlobal(box.size.center(Offset.zero));
          })
          .where(map.contains);
      expect(onScreen, isNotEmpty, reason: '$layerId mark is on screen');
      await tester.tapAt(onScreen.first);
      await settle(tester);
      expect(
        container.read(selectedMapItemProvider)?.layerId,
        layerId,
        reason: 'a tap on the $layerId mark opens its own card',
      );
    }

    await tapAndExpect(find.byKey(const ValueKey('site_bubble_a')), 'sites');
    await tapAndExpect(find.byKey(const ValueKey('planned_mark_a')), 'planned');
    await tapAndExpect(
      find.byKey(const ValueKey('sightings_mark_a')),
      'sightings',
    );
    await tapAndExpect(
      find.byKey(ValueKey('photo_mark_${spot.key}')),
      'photos',
    );
    // A flag takes taps on its label, not on the box it is laid out in.
    await tapAndExpect(
      find.descendant(
        of: find.byType(MapLabelMark),
        matching: find.byType(Text),
      ),
      'records',
    );
    await tapAndExpect(
      find.byKey(const ValueKey('incident_mark_a')),
      'incidents',
    );
    await tapAndExpect(
      find.byKey(const ValueKey('finding_mark_a')),
      'findings',
    );
    await tapAndExpect(find.byKey(const ValueKey('wish_mark_a')), 'wishList');
    expect(tester.takeException(), isNull);
  }

  testWidgets(
    'marks at one site do not cover each other\'s tap '
    'targets',
    tapEveryMarkAtOneSite,
  );

  testWidgets('marks at one site keep their own tap targets at twice the '
      'text size', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tapEveryMarkAtOneSite(tester);
  });

  testWidgets('on a 360 px phone a long chamber name and a long centre '
      'name do not overflow their cards', (tester) async {
    final container = await pumpAt(
      tester,
      const Size(360, 780),
      enabled: const {'chambers', 'diveCentres'},
    );
    for (final selection in const [
      InsightsMapSelection('chambers', 'ch1'),
      InsightsMapSelection('diveCentres', 'c1'),
    ]) {
      container.read(selectedMapItemProvider.notifier).state = selection;
      await settle(tester);
      expect(find.byType(MapRecordCard), findsOneWidget);
      expect(tester.takeException(), isNull, reason: selection.layerId);
      final card = tester.getRect(find.byType(MapRecordCard));
      expect(card.right, lessThanOrEqualTo(360), reason: selection.layerId);
      expect(card.left, greaterThanOrEqualTo(0), reason: selection.layerId);
    }
  });

  testWidgets('in a right-to-left locale the panel, the legend and a card '
      'lay out without overflow', (tester) async {
    final container = await pumpAt(
      tester,
      tall,
      enabled: {for (final l in kInsightsMapLayers) l.id},
      locale: const Locale('ar'),
    );
    expect(tester.takeException(), isNull);
    for (final selection in const [
      InsightsMapSelection('chambers', 'ch1'),
      InsightsMapSelection('findings', 'a'),
      InsightsMapSelection('incidents', 'a'),
    ]) {
      container.read(selectedMapItemProvider.notifier).state = selection;
      await settle(tester);
      expect(find.byType(MapRecordCard), findsOneWidget);
      expect(tester.takeException(), isNull, reason: selection.layerId);
    }
  });

  testWidgets('on a phone the panel scrolls to the last layer and the '
      'legend stays collapsed', (tester) async {
    await pumpAt(tester, phone, embedded: false);
    // Collapsed to its button.
    expect(find.byKey(const ValueKey('insights_map_legend')), findsNothing);
    expect(find.byTooltip('Show legend'), findsOneWidget);

    await tester.tap(find.byTooltip('Show layers'));
    await settle(tester);
    final last = find.byKey(const ValueKey('insights_map_layer_landmarks'));
    await tester.scrollUntilVisible(
      last,
      200,
      scrollable: find
          .descendant(
            of: find.byType(InsightsMapPanel),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(last, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two thousand photo spots and two thousand entry fixes '
      'merge into far fewer marks', (tester) async {
    // Spread over a few degrees, so most merge at the opening zoom.
    LatLng at(int i) => LatLng(10 + (i % 50) * 0.05, -70 + (i ~/ 50) * 0.05);
    await pumpAt(
      tester,
      desktop,
      enabled: const {'sites', 'photos', 'entryExit'},
      photos: [for (var i = 0; i < 2000; i++) _spot(at(i), 1 + i % 5)],
      fixes: [
        for (var i = 0; i < 2000; i++)
          MapDiveFix(diveId: 'd$i', date: _date, entry: at(i)),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(MapMark).evaluate().length, lessThan(400));
  });

  testWidgets('two thousand dives from one shore open one card at the '
      'closest zoom and spread no marks', (tester) async {
    final container = await pumpAt(
      tester,
      desktop,
      enabled: const {'entryExit'},
      fixes: [
        for (var i = 0; i < 2000; i++)
          MapDiveFix(
            diveId: 'd$i',
            date: _date.subtract(Duration(days: i)),
            siteName: 'Salt Pier',
            entry: _home,
          ),
      ],
    );
    controllerOf(tester).move(_home, kInsightsClusterMaxZoom);
    await settle(tester);
    // The merged mark is the one that carries a count.
    final merged = find.byWidgetPredicate(
      (w) => w is MapMark && w.label != null,
    );
    expect(merged, findsOneWidget);

    await tester.tap(merged);
    await settle(tester);

    expect(tester.takeException(), isNull);
    expect(container.read(selectedMapItemProvider)!.members, hasLength(2000));
    expect(
      find.descendant(
        of: find.byType(MapRecordCard),
        matching: find.text('2000 dives'),
      ),
      findsOneWidget,
    );
    expect(find.text('View dives'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('fix_mark_triangleDown_d0')),
      findsNothing,
    );
  });

  testWidgets('with every layer off, fit-all still returns to the sites', (
    tester,
  ) async {
    await pumpAt(tester, desktop, enabled: const {});
    final controller = controllerOf(tester);
    controller.move(const LatLng(60, 100), 6);
    await settle(tester);
    expect(controller.camera.visibleBounds.contains(_home), isFalse);

    await tester.tap(find.byTooltip('Fit All Sites'));
    await settle(tester);
    expect(controller.camera.visibleBounds.contains(_home), isTrue);
  });

  testWidgets('the empty state stays hidden when only Photo density is on '
      'and it has photos to draw', (tester) async {
    await pumpAt(
      tester,
      desktop,
      enabled: const {'photoDensity'},
      sites: const [],
    );
    expect(find.text('No dives on the map yet'), findsNothing);
  });

  testWidgets('a flag holding every record opens a card that stays inside '
      'a short map, with its rows reachable by scrolling', (tester) async {
    // A new diver at one site: every record is the same place. A phone on
    // its side leaves the map little height.
    await pumpAt(
      tester,
      const Size(740, 360),
      enabled: const {'records'},
      records: [
        for (final kind in MapRecordKind.values)
          if (kind != MapRecordKind.northernmost &&
              kind != MapRecordKind.southernmost)
            MapRecordEntry(
              kind: kind,
              diveId: 'd1',
              diveNumber: 1,
              date: _date,
              siteName: 'Site a',
              position: _home,
              value: 12,
            ),
      ],
    );
    await tester.tap(find.byType(MapLabelMark).first);
    await settle(tester);
    expect(tester.takeException(), isNull);

    final card = find.byKey(const ValueKey('map_record_card'));
    final map = tester.getRect(find.byType(FlutterMap));
    final rect = tester.getRect(card);
    expect(rect.top, greaterThanOrEqualTo(map.top));
    expect(rect.bottom, lessThanOrEqualTo(map.bottom));
    expect(
      find.byKey(const ValueKey('map_record_card_title')).hitTestable(),
      findsOneWidget,
    );
    final last = find.byKey(const ValueKey('record_row_highestAltitude'));
    await tester.dragUntilVisible(
      last,
      find.descendant(of: card, matching: find.byType(Scrollable)),
      const Offset(0, -60),
    );
    expect(last.hitTestable(), findsOneWidget);
  });

  testWidgets('with only GPS tracks on, the map is not called empty while '
      'their lines load', (tester) async {
    final gate = Completer<List<GpsTrackPoint>>();
    addTearDown(() {
      if (!gate.isCompleted) gate.complete(const []);
    });
    tester.view.physicalSize = desktop;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await overrides(sites: const [], geometry: () => gate.future),
          enabledInsightsMapLayersProvider.overrideWith(
            (ref) => const {'gpsTracks'},
          ),
        ],
        child: const Scaffold(body: InsightsMapPage(embedded: true)),
      ),
    );
    await settle(tester);
    expect(find.text('No dives on the map yet'), findsNothing);

    gate.complete(const [
      GpsTrackPoint(timestamp: 0, latitude: 12.4, longitude: -68.6),
      GpsTrackPoint(timestamp: 1, latitude: 12.41, longitude: -68.61),
    ]);
    await settle(tester);
    expect(find.text('No dives on the map yet'), findsNothing);
  });

  /// A phone on its side with the layers panel open: the least height a
  /// card is ever given.
  const shortPhone = Size(740, 360);

  /// The card [key] sits inside the map and above the open panel, with its
  /// title showing and the action labelled [action] within reach: in so
  /// little height the whole card scrolls, so the action may need bringing
  /// into view.
  Future<void> expectCardFits(
    WidgetTester tester,
    Key key,
    Key title,
    String action,
  ) async {
    expect(tester.takeException(), isNull);
    final card = find.byKey(key);
    final rect = tester.getRect(card);
    final map = tester.getRect(find.byType(FlutterMap));
    final panelTop = tester.getRect(find.byType(InsightsMapPanel)).top;
    expect(rect.top, greaterThanOrEqualTo(map.top));
    expect(rect.bottom, lessThanOrEqualTo(panelTop));
    expect(find.byKey(title).hitTestable(), findsOneWidget);
    final button = find.descendant(of: card, matching: find.text(action));
    await tester.ensureVisible(button);
    await tester.pump();
    expect(button.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  testWidgets('a site card listing its top categories stays inside a short '
      'map with the panel open, its actions reachable', (tester) async {
    final container = await pumpAt(
      tester,
      shortPhone,
      embedded: false,
      categoryCounts: const {
        'a': {'Night': 3, 'Wreck': 2, 'Training': 1},
      },
    );
    container.read(siteMapColorByProvider.notifier).state =
        const SiteMapColorCategory(SiteMapCategory.tag);
    await tester.tap(find.byTooltip('Show layers'));
    await settle(tester);
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection('sites', 'a');
    await settle(tester);

    await expectCardFits(
      tester,
      const ValueKey('site_map_card'),
      const ValueKey('site_map_card_title'),
      'View dives',
    );
  });

  testWidgets('a card with no scrolling body stays inside a short map with '
      'the panel open, its actions reachable', (tester) async {
    // A planned site's card is a title, a line of facts and two actions.
    final container = await pumpAt(
      tester,
      shortPhone,
      embedded: false,
      enabled: const {'planned'},
    );
    await tester.tap(find.byTooltip('Show layers'));
    await settle(tester);
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection('planned', 'a');
    await settle(tester);

    await expectCardFits(
      tester,
      const ValueKey('map_record_card'),
      const ValueKey('map_record_card_title'),
      'View dives',
    );
  });

  testWidgets('fit-all frames what has loaded while another layer is '
      'still loading', (tester) async {
    // No sited dive, a photo spot on the map, and GPS lines that never
    // arrive: the photos must not wait for the tracks.
    final gate = Completer<List<GpsTrackPoint>>();
    addTearDown(() {
      if (!gate.isCompleted) gate.complete(const []);
    });
    const spot = LatLng(40, -20);
    tester.view.physicalSize = desktop;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await overrides(
            sites: const [],
            photos: [_spot(spot, 3)],
            geometry: () => gate.future,
          ),
          enabledInsightsMapLayersProvider.overrideWith(
            (ref) => const {'photos', 'gpsTracks'},
          ),
        ],
        child: const Scaffold(body: InsightsMapPage(embedded: true)),
      ),
    );
    await settle(tester);
    final controller = controllerOf(tester);
    final opened = controller.camera.zoom;

    await tester.tap(find.byTooltip('Fit All Sites'));
    await settle(tester);
    expect(controller.camera.zoom, greaterThan(opened));
    expect(controller.camera.center.latitude, closeTo(40, 0.5));
    expect(controller.camera.center.longitude, closeTo(-20, 0.5));
    // Still loading, so the map is not called empty.
    expect(find.text('No dives on the map yet'), findsNothing);
  });
}
