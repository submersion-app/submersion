import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/gps_log/domain/entities/gps_track.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_track_map_providers.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/insights/domain/map/map_arrow_records.dart';
import 'package:submersion/features/insights/domain/map/map_chamber_records.dart';
import 'package:submersion/features/insights/domain/map/map_life_records.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/domain/map/map_safety_records.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_arrow_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_life_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_record_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_ring_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_route_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_safety_providers.dart';
import 'package:submersion/features/safety/domain/entities/emergency_info.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/media/data/services/media_serving_recorder.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/media_provenance_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_serving_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../map/site_totals_override.dart';

/// One place every layer has something at: the site, and marks of the
/// layers that share a site's position.
const kMapHome = LatLng(12.08, -68.28);
const kMapAway = LatLng(12.6, -68.9);
final kMapDate = DateTime.utc(2025, 3, 10, 9);

/// Names long enough to overflow a card that does not cut them.
const kLongChamberName =
    'Hyperbaric and Diving Medicine Unit, Queen Elizabeth Hospital, '
    'Martindales Road, St. Michael';
const kLongBuddyName =
    'Maximiliana Alexandrovna Featherstonehaugh-Cholmondeley '
    '(Port Douglas)';
const kLongCentreName =
    'Buddy Dive Resort and Technical Diving Training Centre, Kralendijk';

SiteMapAggregate mapSite(String id, LatLng at) => SiteMapAggregate(
  siteId: id,
  name: 'Site $id',
  latitude: at.latitude,
  longitude: at.longitude,
  values: const SiteMapValues(diveCount: 4, runtimeSeconds: 600),
);

MapPhotoSpot mapSpot(LatLng at, int count) => MapPhotoSpot(
  position: at,
  count: count,
  first: kMapDate,
  last: kMapDate,
  diveIds: const {'d1'},
  sampleIds: const [],
);

/// Small fixtures for every layer of the Insights map, for the page's
/// tests. [sites], [fixes], [photos] and [records] can be replaced for a
/// test that needs a particular arrangement; with [withSites] false the
/// test overrides the sites and the dives off the map itself.
Future<List<Object>> mapPageOverrides({
  bool withSites = true,
  List<SiteMapAggregate>? sites,
  List<MapDiveFix>? fixes,
  List<MapPhotoSpot>? photos,
  List<MapRecordEntry>? records,
  Map<String, Map<String, int>> categoryCounts = const {},
  Future<List<GpsTrackPoint>> Function()? geometry,
}) async => [
  ...await getBaseOverrides(),
  if (withSites) ...[
    siteTotalsOverride((ref) async => sites ?? [mapSite('a', kMapHome)]),
    offMapDivesOverride((ref) async => const []),
  ],
  siteJourneyPairsProvider.overrideWith((ref) async => const []),
  siteMapCategoryCountsProvider.overrideWith((ref, c) async => categoryCounts),
  mapDiveFixesProvider.overrideWith(
    (ref) async => MapDiveFixes(
      fixes ??
          [
            MapDiveFix(
              diveId: 'd1',
              date: kMapDate,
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
            date: kMapDate,
            siteName: 'Site a',
            position: kMapHome,
            value: 40,
          ),
        ],
  ),
  mapSeasonsProvider.overrideWith(
    (ref) async => const MapSeasons(
      diverId: null,
      bySite: {
        'a': [0, 0, 1, 0, 0, 0, 3, 0, 0, 0, 0, 0],
      },
    ),
  ),
  mapBuddiesProvider.overrideWith(
    (ref) async => const MapBuddies(
      diverId: null,
      buddies: [MapBuddy(id: 'kim', label: kLongBuddyName, dives: 3)],
      bySite: {
        'a': MapBuddySite(byBuddy: {'kim': 3}, noBuddy: 1, dives: 4),
      },
    ),
  ),
  // Both arrows point south, side by side in their lanes.
  mapCurrentsProvider.overrideWith(
    (ref) async => const MapArrows(
      diverId: null,
      bySite: {
        'a': MapArrowTally(
          headings: {CurrentDirection.south: MapHeadingTally(dives: 4)},
        ),
      },
    ),
  ),
  mapWindsProvider.overrideWith(
    (ref) async => const MapArrows(
      diverId: null,
      bySite: {
        'a': MapArrowTally(
          headings: {
            CurrentDirection.north: MapHeadingTally(
              dives: 4,
              speedSum: 20,
              speedDives: 4,
            ),
          },
        ),
      },
    ),
  ),
  mapPlannedSitesProvider.overrideWith(
    (ref) async => MapPlannedSites([
      MapPlannedSite(
        siteId: 'a',
        name: 'Site a',
        position: kMapHome,
        count: 2,
        next: kMapDate,
      ),
    ], 0),
  ),
  mapTracksProvider.overrideWith(
    (ref) async =>
        MapTracks([MapTrackRef(id: 'g1', start: kMapDate, end: kMapDate)], 1),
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
          start: kMapDate,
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
        position: kMapHome,
        sightings: 3,
        dives: 2,
        top: [MapSpeciesCount(speciesId: 's1', name: 'Tarpon', sightings: 3)],
        speciesCount: 1,
      ),
    ], 0),
  ),
  mapPhotosProvider.overrideWith(
    (ref) async => MapPhotos(photos ?? [mapSpot(kMapHome, 7)], 0),
  ),
  mapPhotoSpotItemsProvider.overrideWith(
    (ref, key) async => const <MediaItem>[],
  ),
  mapIncidentsProvider.overrideWith(
    (ref) async => groupIncidentSites([
      MapIncident(
        id: 'i1',
        occurredAt: kMapDate,
        category: IncidentCategory.buoyancy,
        severity: IncidentSeverity.moderate,
        diveId: 'd1',
        siteId: 'a',
        siteName: 'Site a',
        position: kMapHome,
      ),
    ]),
  ),
  mapSafetyFindingsProvider.overrideWith(
    (ref) async => const MapSafetyFindings(
      sites: [
        MapFindingSite(
          siteId: 'a',
          name: 'Site a',
          position: kMapHome,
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
          name: kLongCentreName,
          position: const LatLng(12.15, -68.27),
          dives: 4,
          firstDive: kMapDate,
          lastDive: kMapDate,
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
            name: kLongChamberName,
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
            position: kMapHome,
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
        position: kMapHome,
        trips: [MapWishTrip(tripId: 't1', name: 'Bonaire')],
      ),
    ], 0),
  ),
  mapUndivedSitesProvider.overrideWith(
    (ref) async => const MapUndived([
      MapUndivedSite(
        siteId: 'u1',
        name: 'Site u1',
        position: LatLng(12.7, -68.4),
      ),
    ], 0),
  ),
  mapLandmarksProvider.overrideWith(
    (ref) async => const MapLandmarks([
      MapLandmark(
        id: 'f1',
        siteId: 'a',
        siteName: 'Site a',
        typeName: 'wreck',
        position: LatLng(12.0805, -68.2805),
      ),
    ], 0),
  ),
  mediaStoreAttachedProvider.overrideWith((ref) async => true),
  mediaQueueFactsProvider.overrideWith((ref, id) => Stream.value(null)),
  mediaStoreIdentityProvider.overrideWith((ref) async => null),
  currentDeviceIdProvider.overrideWith((ref) async => 'dev-a'),
  mediaServingRecorderProvider.overrideWithValue(MediaServingRecorder()),
];
