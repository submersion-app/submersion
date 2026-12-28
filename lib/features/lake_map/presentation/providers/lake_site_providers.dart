import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_3d/domain/spatial/site_seascape_geometry_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_feature.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';
import 'package:submersion/features/nav_track/domain/nav_track_georef.dart';

const _log = LoggerService('lakeSite');

/// The lake pack water a dive site lies in or next to (issue #5327); null
/// without one, without coordinates, or while the pack cannot be read: the
/// site's seascape then keeps its own terrain.
final siteLakeProvider = FutureProvider.autoDispose.family<LakeWater?, String>((
  ref,
  siteId,
) async {
  final site = await ref.watch(siteProvider(siteId).future);
  final location = site?.location;
  if (location == null) return null;
  return ref.watch(positionLakeProvider(location).future);
});

/// The lake pack water at a position (issue #6203): the site's own, or the
/// GPS entry of a dive without a site. Null as for [siteLakeProvider].
final positionLakeProvider = FutureProvider.autoDispose
    .family<LakeWater?, GeoPoint>((ref, position) async {
      try {
        // From the coverage known on the device, never a wait on the pack
        // host: a lake the coverage gains later rebuilds this.
        return await ref.watch(lakeAtProvider(position).future);
      } on Object catch (e) {
        _log.warning('Lake unknown, keeping the seascape', error: e);
        return null;
      }
    });

/// What the lake renderer shows around one dive site: the site's recent
/// dive paths, the diver's sites in the lake and the site's features.
class LakeSiteOverlay {
  const LakeSiteOverlay({
    this.water,
    required this.center,
    required this.paths,
    required this.sites,
    required this.features,
  });

  /// The pack lake the place lies in, whose sites [sites] then are; null
  /// outside every pack lake, where they are the ones nearby. It says where
  /// the place is, not what the scene stands on: a site in a lake whose
  /// terrain would not load is drawn on its sea terrain, among the lake's
  /// sites.
  final LakeWater? water;

  /// The site's own position, or the bare one the scene was opened at, where
  /// the camera starts.
  final GeoPoint center;
  final List<LakeOverlayPath> paths;
  final List<DiveSite> sites;
  final List<SiteFeature> features;
}

/// The lake renderer's view of a site: in a pack lake with the diver's sites
/// in that lake, anywhere else with the ones nearby. Null for a site
/// without a position. Keyed like the seascape, so the site variant with
/// one played back path ([SiteSeascapeRequest.isolatePaths]) leaves the
/// others out.
final lakeSiteOverlayProvider = FutureProvider.autoDispose
    .family<LakeSiteOverlay?, SiteSeascapeRequest>((ref, request) async {
      final water = await ref.watch(siteLakeProvider(request.siteId).future);
      final site = await ref.watch(siteProvider(request.siteId).future);
      final center = site?.location;
      if (center == null) return null;
      final inputs = request.isolatePaths
          ? const <SiteDivePathInput>[]
          : await siteDivePathInputs(ref, request.siteId, center);
      final sites = await ref.watch(
        water == null
            ? sitesNearProvider(center).future
            : lakeSitesProvider(water.id).future,
      );
      final features = await ref.watch(
        siteFeaturesProvider(request.siteId).future,
      );
      return LakeSiteOverlay(
        water: water,
        center: center,
        paths: [
          for (final input in inputs)
            lakePathOf(
              id: input.diveId,
              path: input.path,
              start: offsetToGeoPoint(
                center,
                east: input.anchor.east,
                north: input.anchor.north,
              ),
            ),
        ],
        sites: sites,
        features: features,
      );
    });

/// The path being played back in the lake renderer: the line itself, where
/// its shape came from, for the caption that says so, and whether the dive
/// has a linked route to switch to.
typedef LakeActivePath = ({
  LakeOverlayPath path,
  PathProvenance provenance,
  String? sourceLabel,
  bool hasLinkedRoute,
});

/// The path being played back in the lake renderer; null without a usable
/// one.
final lakeActivePathProvider = FutureProvider.autoDispose
    .family<LakeActivePath?, SiteActivePathOverlayRequest>((
      ref,
      request,
    ) async {
      final site = await ref.watch(siteProvider(request.siteId).future);
      final center = site?.location;
      if (center == null) return null;
      return lakeActivePathFrom(ref, (
        pathId: request.pathId,
        source: request.source,
      ), center);
    });

/// The path [request] names for the lake renderer; null without a usable
/// one. A path without its own start is placed at [fallbackStart], as in the
/// seascape.
Future<LakeActivePath?> lakeActivePathFrom(
  Ref ref,
  ActivePathRef request,
  GeoPoint fallbackStart,
) async {
  final source = await ref.watch(siteActivePathSourceProvider(request).future);
  if (source == null) return null;
  return (
    path: lakePathOf(
      id: request.pathId,
      path: source.path,
      start: source.anchorPoint ?? fallbackStart,
      active: true,
    ),
    provenance: source.path.provenance,
    sourceLabel: source.path.sourceLabel,
    hasLinkedRoute: source.hasLinkedRoute,
  );
}

/// [path] (metres east and north of its start, depth) as WGS84 points
/// starting at [start], with its timeline and its markers.
LakeOverlayPath lakePathOf({
  required String id,
  required ReckonedPath path,
  required GeoPoint start,
  bool active = false,
}) {
  final points = <LakeOverlayPoint>[];
  final times = <double>[];
  for (final p in path.points) {
    final geo = offsetToGeoPoint(start, east: p.east, north: p.north);
    points.add(
      LakeOverlayPoint(
        longitude: geo.longitude,
        latitude: geo.latitude,
        depthMeters: p.depth,
      ),
    );
    times.add(p.timeSeconds);
  }
  return LakeOverlayPath(
    id: id,
    points: points,
    active: active,
    timesSeconds: times,
    markers: [
      for (final marker in path.markers)
        // One pointing past the path's samples has no place on the line.
        if (marker.pointIndex >= 0 && marker.pointIndex < points.length)
          (point: points[marker.pointIndex], label: marker.label),
    ],
  );
}
