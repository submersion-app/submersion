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
import 'package:submersion/features/nav_track/domain/nav_track_georef.dart';

const _log = LoggerService('lakeSite');

/// The lake pack water a dive site lies in or next to (issue #5327); null
/// without one, without coordinates, or while the pack cannot be read: the
/// site's seascape then keeps its own terrain.
///
/// Never waits for the network, since every site's 3D view waits for this
/// answer: while the published pack is still loading (or cannot be reached)
/// it answers from the copy kept on disk, or null without one, and answers
/// again once the pack has loaded.
final siteLakeProvider = FutureProvider.autoDispose.family<LakeWater?, String>((
  ref,
  siteId,
) async {
  final site = await ref.watch(siteProvider(siteId).future);
  final location = site?.location;
  if (location == null) return null;
  // Watched as a state, not awaited: this rebuilds when the pack settles.
  final live = ref.watch(lakeLocatorProvider);
  if (live.hasValue) return live.value?.waterAt(location);
  try {
    final kept = await ref.watch(lakeKeptLocatorProvider.future);
    return kept?.waterAt(location);
  } on Object catch (e) {
    _log.warning('Lake of site unknown, keeping the seascape', error: e);
    return null;
  }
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

/// The path being played back in the lake renderer, and whether the dive
/// has a linked route to switch to; null without a usable path.
final lakeActivePathProvider = FutureProvider.autoDispose
    .family<
      ({LakeOverlayPath path, bool hasLinkedRoute})?,
      SiteActivePathOverlayRequest
    >((ref, request) async {
      final site = await ref.watch(siteProvider(request.siteId).future);
      final center = site?.location;
      if (center == null) return null;
      final source = await ref.watch(
        siteActivePathSourceProvider(request).future,
      );
      if (source == null) return null;
      return (
        path: lakePathOf(
          id: request.pathId,
          path: source.path,
          // A path without its own start is placed at the site, as in the
          // seascape.
          start: source.anchorPoint ?? center,
          active: true,
        ),
        hasLinkedRoute: source.hasLinkedRoute,
      );
    });

/// [path] (metres east and north of its start, depth) as WGS84 points
/// starting at [start], with its timeline.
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
  );
}
