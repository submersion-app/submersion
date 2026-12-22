import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import 'package:submersion/features/nav_track/domain/nav_track_georef.dart';

/// The lake pack water a dive site lies in or next to (issue #5327); null
/// without one, without coordinates, or while the pack cannot be read: the
/// site's seascape then keeps its own terrain.
///
/// Never waits for the network, since every site's 3D view waits for this
/// answer: it decides with the coverage known on the device
/// ([lakeLocatorProvider]), the copy kept from an earlier run until a check
/// brings the published release, and answers again when that changes it.
final siteLakeProvider = FutureProvider.autoDispose.family<LakeWater?, String>((
  ref,
  siteId,
) async {
  final site = await ref.watch(siteProvider(siteId).future);
  final location = site?.location;
  if (location == null) return null;
  final locator = await ref.watch(lakeLocatorProvider.future);
  return locator?.waterAt(location);
});

/// What the lake renderer shows around one dive site: the site's recent
/// dive paths, the diver's sites in the lake and the site's features.
class LakeSiteOverlay {
  const LakeSiteOverlay({
    required this.water,
    required this.center,
    required this.paths,
    required this.sites,
    required this.features,
  });

  final LakeWater water;

  /// The site's own position, where the camera starts.
  final GeoPoint center;
  final List<LakeOverlayPath> paths;
  final List<DiveSite> sites;
  final List<SiteFeature> features;
}

/// The lake renderer's view of a site in a pack lake; null for a site in no
/// pack lake. Keyed like the seascape, so the site variant with one played
/// back path ([SiteSeascapeRequest.isolatePaths]) leaves the others out.
final lakeSiteOverlayProvider = FutureProvider.autoDispose
    .family<LakeSiteOverlay?, SiteSeascapeRequest>((ref, request) async {
      final water = await ref.watch(siteLakeProvider(request.siteId).future);
      if (water == null) return null;
      final site = await ref.watch(siteProvider(request.siteId).future);
      final center = site?.location;
      if (center == null) return null;
      final inputs = request.isolatePaths
          ? const <SiteDivePathInput>[]
          : await siteDivePathInputs(ref, request.siteId, center);
      final sites = await ref.watch(lakeSitesProvider(water.id).future);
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

/// The path being played back in the lake renderer.
class LakeActivePath {
  const LakeActivePath({
    required this.path,
    required this.provenance,
    this.sourceLabel,
    this.hasLinkedRoute = false,
  });

  final LakeOverlayPath path;

  /// Where the path's shape came from, for the caption that tells a recorded
  /// route from an estimate; [sourceLabel] names a recorded route's source.
  final PathProvenance provenance;
  final String? sourceLabel;

  /// Whether the dive has a linked route to switch to.
  final bool hasLinkedRoute;
}

/// The path being played back in the lake renderer; null without a usable
/// path.
final lakeActivePathProvider = FutureProvider.autoDispose
    .family<LakeActivePath?, SiteActivePathOverlayRequest>((
      ref,
      request,
    ) async {
      final site = await ref.watch(siteProvider(request.siteId).future);
      final center = site?.location;
      if (center == null) return null;
      final source = await ref.watch(
        siteActivePathSourceProvider(request).future,
      );
      if (source == null) return null;
      return LakeActivePath(
        path: lakePathOf(
          id: request.pathId,
          path: source.path,
          // A path without its own start is placed at the site, as in the
          // seascape.
          start: source.anchorPoint ?? center,
          active: true,
        ),
        provenance: source.path.provenance,
        sourceLabel: source.path.sourceLabel,
        hasLinkedRoute: source.hasLinkedRoute,
      );
    });

/// [path] (metres east and north of its start, depth) as WGS84 points
/// starting at [start], with its timeline and the markers set along it. A
/// marker pointing past the path's samples is left out, as in the seascape.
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
    marks: [
      for (final marker in path.markers)
        if (marker.pointIndex >= 0 && marker.pointIndex < points.length)
          LakePathMark(label: marker.label, point: points[marker.pointIndex]),
    ],
  );
}
