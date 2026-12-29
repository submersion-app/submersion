import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';

import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/data/terrain_imagery_service.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_lod.dart';
import 'package:submersion/features/bathymetry/domain/terrain_imagery_frame.dart';
import 'package:submersion/features/bathymetry/presentation/terrain_imagery_providers.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/dive_3d/application/spatial_providers.dart';
import 'package:submersion/features/dive_3d/domain/scene_3d.dart';
import 'package:submersion/features/dive_3d/domain/spatial/bathymetry_terrain_builder.dart';
import 'package:submersion/features/dive_3d/domain/spatial/contour_builder.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_axes.dart';
import 'package:submersion/features/dive_3d/domain/spatial/site_active_path_overlay_builder.dart';
import 'package:submersion/features/dive_3d/domain/spatial/site_seascape_geometry_service.dart';
import 'package:submersion/features/dive_3d/domain/spatial/spatial_projection.dart';
import 'package:submersion/features/dive_3d/domain/spatial/wall_highlight_builder.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/nav_track/domain/nav_track_path_adapter.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Terminal states for the site seascape. The provider ALWAYS resolves to
/// one of these — a null/silent-spinner path does not exist (PR #659).
sealed class SiteSeascapeState {
  const SiteSeascapeState();
}

class SiteSeascapeReady extends SiteSeascapeState {
  final Scene3d scene;
  final String sourceId;
  final double resolutionMeters;
  final SeascapeAxisInputs axisInputs;

  /// The (downsampled) grid the terrain was built from — hover inspection
  /// reads per-cell coordinates and depth from it.
  final BathymetryGrid grid;

  /// Labeled contour levels with their scene-space anchor candidates; the
  /// chrome painter picks the camera-nearest anchor per frame.
  final List<ContourLabelSpec> contourLabels;

  /// The stitched terrain imagery when the surface mode drapes map tiles
  /// and the mosaic has resolved; attached UI-side (never crosses the
  /// compute() isolate). The viewport samples image + white texel from it.
  final TerrainImagery? imagery;

  const SiteSeascapeReady({
    required this.scene,
    required this.sourceId,
    required this.resolutionMeters,
    required this.axisInputs,
    required this.grid,
    this.contourLabels = const [],
    this.imagery,
  });
}

class SiteSeascapeNoCoordinates extends SiteSeascapeState {
  const SiteSeascapeNoCoordinates();
}

class SiteSeascapeNoData extends SiteSeascapeState {
  const SiteSeascapeNoData();
}

/// Heaviest sites stay readable: newest dives first, capped.
const int _maxDivePaths = 30;

/// Below this cell count the scene builds synchronously (widget-test
/// FakeAsync deadlock rule); above it, in a compute() isolate.
const int _isolateCellThreshold = 4000;

/// Where a dive's reconstructed [path] starts. A linked primary route
/// carries its own georeferenced start point ([routeAnchor]), set by the
/// diver on the alignment page; when the path IS that measured route, it is
/// used in place of the dive's own [entry] fix (mirrors spatial_providers
/// .dart's per-dive scene). Gated on provenance: a dive whose path fell back
/// to dead reckoning (route toggled off, or too short) must anchor at its
/// own entry fix, not the route's, or the dead-reckoned path renders offset
/// from where it was actually reckoned from. Shared by the site scene and
/// the played-back path so the cursor stays on the drawn ribbon.
GeoPoint? _divePathAnchor(
  ReckonedPath path, {
  required GeoPoint? routeAnchor,
  required GeoPoint? entry,
}) =>
    path.provenance == PathProvenance.measured ? (routeAnchor ?? entry) : entry;

/// The reconstructed paths of the newest dives at [siteId] (at most
/// [_maxDivePaths]), each with its anchor as an offset from the site's
/// [center]. Shared by the site's seascape and the lake renderer, so both
/// draw the same paths.
Future<List<SiteDivePathInput>> siteDivePathInputs(
  Ref ref,
  String siteId,
  GeoPoint center,
) async {
  final divePaths = <SiteDivePathInput>[];
  final allDives = await ref.watch(divesProvider.future);
  final atSite = allDives.where((d) => d.site?.id == siteId).toList()
    ..sort(
      (a, b) =>
          (b.entryTime ?? b.dateTime).compareTo(a.entryTime ?? a.dateTime),
    );
  // Reconstruct all paths concurrently: each resolution touches the DB
  // and does dead-reckoning work, so N sequential awaits would stack
  // latency.
  final kept = atSite.take(_maxDivePaths).toList();
  final paths = await Future.wait(
    kept.map((d) => ref.watch(spatialReckonedPathProvider(d.id).future)),
  );
  // Each dive's linked primary route, for its anchor (see
  // _divePathAnchor).
  final routes = await Future.wait(
    kept.map((d) => ref.watch(primaryNavTrackForDiveProvider(d.id).future)),
  );
  for (var i = 0; i < kept.length; i++) {
    final path = paths[i];
    if (path == null || path.points.length < 2) continue;
    final anchorPoint = _divePathAnchor(
      path,
      routeAnchor: routes[i]?.anchor,
      entry: kept[i].entryLocation,
    );
    divePaths.add(
      SiteDivePathInput(
        diveId: kept[i].id,
        path: path,
        anchor: anchorPoint == null
            ? (east: 0.0, north: 0.0)
            : enuOffsetMeters(center, anchorPoint),
      ),
    );
  }
  return divePaths;
}

/// How long a site's scene is kept once built, whether or not anything
/// still watches it. See [siteSeascapeProvider].
const Duration siteSeascapeRetention = Duration(minutes: 2);

/// [siteSeascapeProvider]'s family key. [isolatePaths] is false for the
/// plain site view (every dive/route at the site drawn as a static line,
/// the Site Details card and the sites map's 3D mode) and true when the
/// scene is only ever shown with one dive's or route's own path layered on
/// top via `SiteActivePathOverlay` (`SiteTerrainPane.playbackContext` set):
/// every other dive's path would otherwise still be reconstructed and drawn
/// only to sit unexplained behind the one the diver actually opened (issue
/// #3571). A record, not a bare [String], specifically so this distinction
/// is part of the cache key: the two variants of one site's scene must
/// never collide in the provider's cache or overwrite one another.
typedef SiteSeascapeRequest = ({String siteId, bool isolatePaths});

/// A [SiteSeascapeRequest] for the plain, every-path site view -- the
/// shorthand every caller used before [isolatePaths] existed.
SiteSeascapeRequest siteSeascapeRequest(String siteId) =>
    (siteId: siteId, isolatePaths: false);

/// A site's 3D scene: terrain, strata, contours and its recent dive paths
/// (or, when [SiteSeascapeRequest.isolatePaths] is set, no dive paths at
/// all -- see [SiteSeascapeRequest]).
///
/// Auto-disposed, but kept for [siteSeascapeRetention] after it builds. The
/// Site Details card builds the scene of every site a diver views, so a
/// keep-forever family would hold one scene per site viewed for the rest of
/// the session; the window still makes flipping the sites map back to 3D,
/// or reopening fullscreen, instant shortly after a site is opened.
final siteSeascapeProvider = FutureProvider.autoDispose
    .family<SiteSeascapeState, SiteSeascapeRequest>((ref, request) async {
      final siteId = request.siteId;
      retainFor(ref, siteSeascapeRetention);
      final site = await ref.watch(siteProvider(siteId).future);
      final center = site?.location;
      if (site == null || center == null) {
        return const SiteSeascapeNoCoordinates();
      }

      final grid = await ref.watch(
        bathymetryGridProvider(BathymetryRepository.quantize(center)).future,
      );
      if (grid == null) return const SiteSeascapeNoData();

      // Isolated to one dive's/route's own path (drawn separately, on top,
      // via SiteActivePathOverlay): every other dive at the site would
      // otherwise be reconstructed here only to be hidden again, the exact
      // wasted work issue #3571 is about.
      final divePaths = request.isolatePaths
          ? const <SiteDivePathInput>[]
          : await siteDivePathInputs(ref, siteId, center);

      final box = BathymetryTerrainBuilder.enuBounds(grid, center);
      final sites = await ref.watch(sitesProvider.future);
      final nearby = <NearbySiteInput>[];
      for (final s in sites) {
        final sLoc = s.location;
        if (s.id == siteId || sLoc == null) continue;
        final off = enuOffsetMeters(center, sLoc);
        final inside =
            off.east >= box.minEast &&
            off.east <= box.maxEast &&
            off.north >= box.minNorth &&
            off.north <= box.maxNorth;
        if (inside) {
          nearby.add(NearbySiteInput(siteId: s.id, name: s.name, offset: off));
        }
      }

      // Diver-placed annotations, flattened to the site's local frame so the
      // whole input still crosses compute().
      final features =
          ref.watch(siteFeaturesProvider(siteId)).valueOrNull ?? const [];
      final featureInputs = [
        for (final f in features)
          SiteFeatureMarkerInput(
            id: f.id,
            typeName: f.typeName,
            label: f.name,
            offset: enuOffsetMeters(center, GeoPoint(f.latitude, f.longitude)),
            depthMeters: f.depthMeters,
          ),
      ];

      // Terrain appearance and the depth unit shape the geometry (contour
      // levels, ramp colors, wall threshold), so the scene rebuilds when the
      // diver changes either.
      final appearance = ref.watch(
        settingsProvider.select((s) => s.seascapeAppearance.forGeometry),
      );
      final depthUnit = ref.watch(settingsProvider.select((s) => s.depthUnit));

      // Imagery drape: non-blocking. While the mosaic loads (or offline) the
      // scene renders with depth colors and rebuilds when it lands.
      TerrainImagery? imagery;
      if (appearance.surfaceMode != SeascapeSurfaceMode.depth) {
        final mapStyle = ref.watch(settingsProvider.select((s) => s.mapStyle));
        final cell = BathymetryRepository.quantize(center);
        imagery = ref
            .watch(
              terrainImageryProvider((
                lat: cell.lat,
                lon: cell.lon,
                style: mapStyle,
              )),
            )
            .valueOrNull;
      }

      final exaggerationOverride = ref.watch(
        settingsProvider.select(
          (s) => s.seascapeVerticalExaggerationOverrides[siteId],
        ),
      );
      final input = SiteSeascapeInput(
        grid: grid,
        center: center,
        siteName: site.name,
        siteMaxDepth: site.maxDepth,
        divePaths: divePaths,
        nearbySites: nearby,
        features: featureInputs,
        appearance: appearance,
        displayUnitInMeters: depthUnit == DepthUnit.feet ? 0.3048 : 1.0,
        depthSymbol: depthUnit.symbol,
        imageryFrame: imagery?.frame,
        verticalExaggerationOverride: exaggerationOverride,
      );
      final built = grid.rows * grid.cols > _isolateCellThreshold
          ? await compute(_buildScene, input)
          : const SiteSeascapeGeometryService().buildWithLabels(input);
      // Mirrors SiteSeascapeGeometryService's depth budget so the axes and the
      // terrain agree on the scene frame: scaled from the measured grid alone,
      // not the site's recorded max depth (which may sit outside this box).
      final maxDepth = math.max(grid.maxDepthMeters, 1.0);
      return SiteSeascapeReady(
        scene: built.scene,
        sourceId: grid.sourceId,
        resolutionMeters: grid.resolutionMeters,
        grid: grid,
        contourLabels: built.contourLabels,
        imagery: imagery,
        axisInputs: (
          minEast: box.minEast,
          maxEast: box.maxEast,
          minNorth: box.minNorth,
          maxNorth: box.maxNorth,
          maxDepth: maxDepth,
          verticalExaggeration: built.verticalExaggeration,
        ),
      );
    });

({
  Scene3d scene,
  List<ContourLabelSpec> contourLabels,
  double verticalExaggeration,
})
_buildScene(SiteSeascapeInput input) =>
    const SiteSeascapeGeometryService().buildWithLabels(input);

/// An additional, finer terrain patch layered on top of the always-loaded
/// base square when the diver zooms in past `overview` (see
/// `bathymetry_lod.dart`). [detailLimitReached] flags the case where the
/// FINEST stage's (`BathymetryLodStage.values.last`, currently `superFine`)
/// grid came back no meaningfully sharper than the base grid -- the source
/// simply has nothing finer for this spot -- so the UI can show a quiet
/// "no more detail here" hint instead of implying more zoom would help.
class SiteSeascapePatchLayer {
  /// The patch's own terrain mesh plus its contour/steep-wall overlays,
  /// recomputed against the PATCH grid (not the base's) so the finer
  /// stage carries the same information the base square does -- not just a
  /// sharper terrain color ramp. None are `drapedOnTerrain`: sharing the
  /// base terrain's depth-sort group is what caused the original
  /// z-fighting (see the terrain layer's own doc below). Instead they all
  /// share one [SceneLayer.localMergeGroup] key, so the renderer batches
  /// and depth-sorts them TOGETHER against the patch's own terrain -- far
  /// side of a steep patch wall still hides behind the near side, and a
  /// contour riding the back of a ridge still hides behind it -- without
  /// ever joining the base terrain's separate merge group.
  final List<SceneLayer> layers;
  final BathymetryLodStage stage;
  final bool detailLimitReached;

  /// The grid [layers] was built from -- exposed so a consumer can build
  /// its own hover picker against the patch's finer terrain (see
  /// patch_aware_hover_picker.dart's `PatchAwareHoverPicker`) instead of only ever
  /// picking against the coarser base grid even where the patch visually
  /// covers it.
  final BathymetryGrid grid;

  const SiteSeascapePatchLayer({
    required this.layers,
    required this.stage,
    required this.detailLimitReached,
    required this.grid,
  });
}

/// How much finer the `fine` stage's patch grid must be than the base grid
/// to count as genuinely more detail. A simple, documented heuristic (not a
/// real resolution comparison across sources): a patch declaring at least
/// 10% finer resolution than the base grid is treated as real extra detail,
/// anything coarser as the source topping out.
const double _detailLimitResolutionRatio = 0.9;

/// Isolate input for [_buildPatchLayers] -- a plain, sendable bundle of
/// everything the patch's terrain AND its contour/steep-wall overlays need,
/// mirroring how [SiteSeascapeInput] already crosses the [compute] boundary
/// for the base build.
class _PatchSceneInput {
  final BathymetryGrid grid;
  final GeoPoint center;
  final SpatialProjection projection;
  final SeascapeAppearance appearance;
  final TerrainImageryFrame? imageryFrame;
  final double displayUnitInMeters;
  final String depthSymbol;

  const _PatchSceneInput({
    required this.grid,
    required this.center,
    required this.projection,
    required this.appearance,
    required this.imageryFrame,
    required this.displayUnitInMeters,
    required this.depthSymbol,
  });
}

/// The patch's terrain plus its own contour/steep-wall overlays, all
/// computed against [input.grid] -- the finer patch grid, not the base
/// square -- so the patch carries the same kind of information the base
/// terrain does. Every returned layer is explicitly non-draped (contours
/// and the wall highlight default to `drapedOnTerrain: true` when built for
/// the base scene; that flag is what pulls a layer into the shared,
/// depth-sorted merge group, and that merge is exactly what z-fights when
/// the patch's own near-coplanar terrain shares it with the base terrain's
/// -- see [SiteSeascapePatchLayer]'s own doc). Instead every layer here
/// carries the same [_patchMergeGroup] key, so the renderer's own local
/// merge group depth-sorts the patch's terrain, contours and wall highlight
/// together -- correct occlusion on the patch's own steep terrain -- while
/// staying out of the base terrain's separate merge group entirely.
const Object _patchMergeGroup = 'lodPatch';

List<SceneLayer> _buildPatchLayers(_PatchSceneInput input) {
  final terrain = BathymetryTerrainBuilder.build(
    grid: input.grid,
    center: input.center,
    projection: input.projection,
    rampMaxDepthMeters: input.appearance.rampMaxDepthMeters,
    rampBanded: input.appearance.rampBanded,
    surfaceMode: input.appearance.surfaceMode,
    imageryFrame: input.imageryFrame,
  );
  final layers = <SceneLayer>[
    SceneLayer(terrain.terrain, localMergeGroup: _patchMergeGroup),
  ];

  final contours = buildContourLayers(
    grid: input.grid,
    center: input.center,
    projection: input.projection,
    appearance: input.appearance,
    displayUnitInMeters: input.displayUnitInMeters,
    depthSymbol: input.depthSymbol,
  );
  for (final layer in contours.layers) {
    layers.add(
      SceneLayer(
        layer.mesh,
        overlay: layer.overlay,
        localMergeGroup: _patchMergeGroup,
      ),
    );
  }

  final wallMesh = buildWallHighlightMesh(
    grid: input.grid,
    center: input.center,
    projection: input.projection,
    thresholdDeg: input.appearance.wallAngleDeg,
  );
  if (wallMesh != null) {
    layers.add(
      SceneLayer(
        wallMesh,
        overlay: SceneOverlay.steepWalls,
        localMergeGroup: _patchMergeGroup,
      ),
    );
  }

  return layers;
}

/// The additional LOD patch layer for one site at the current LOD [stage]
/// (see `bathymetry_lod.dart`), built in the SAME coordinate frame as the
/// base scene's terrain -- it must reuse the base scene's
/// [SpatialProjection] bounds (not derive its own from the smaller patch
/// grid's extent), or the patch mesh would be scaled inconsistently with the
/// base terrain it sits on top of. Returns null whenever there is nothing
/// additional to render: the `overview` stage (no patch), the base scene not
/// ready yet, or no patch grid available (a source that cannot deliver
/// anything for this span is rejected the same way the base fetch would
/// reject it -- see `BathymetryResolver.resolve`'s quality floors).
///
/// Keyed by the discrete [BathymetryLodStage], not the raw zoom scalar --
/// computed at the call site (`SiteTerrainPane`) via
/// [bathymetryLodStageForZoom] -- so every settled zoom within one stage's
/// range shares the same cache entry instead of minting a new, never-freed
/// one per pixel of scroll. `autoDispose` for the same reason
/// [bathymetryPatchGridProvider] is: a site/stage combination no longer
/// being watched frees its (comparatively heavy, per-site) mesh.
final siteSeascapePatchLayerProvider = FutureProvider.autoDispose
    .family<
      SiteSeascapePatchLayer?,
      ({String siteId, BathymetryLodStage stage, bool isolatePaths})
    >((ref, request) async {
      if (request.stage == BathymetryLodStage.overview) return null;

      // Matches whichever SiteSeascapeRequest.isolatePaths SiteTerrainPane's
      // own base-scene watch is using, so an isolated (one-path) view never
      // forces a second, full-site reconstruction just for this patch.
      final base = await ref.watch(
        siteSeascapeProvider((
          siteId: request.siteId,
          isolatePaths: request.isolatePaths,
        )).future,
      );
      if (base is! SiteSeascapeReady) return null;

      final site = await ref.watch(siteProvider(request.siteId).future);
      final center = site?.location;
      if (center == null) return null;

      final patchGrid = await ref.watch(
        bathymetryPatchGridProvider((
          lat: center.latitude,
          lon: center.longitude,
          spanMeters: request.stage.spanMeters,
          maxDim: request.stage.maxGridDim,
        )).future,
      );
      if (patchGrid == null) return null;

      final appearance = ref.watch(
        settingsProvider.select((s) => s.seascapeAppearance.forGeometry),
      );
      final depthUnit = ref.watch(settingsProvider.select((s) => s.depthUnit));
      // Carries the base scene's own vertical exaggeration (see #2141 and
      // site_seascape_geometry_service.dart), not SpatialProjection's 1.0
      // default. The factor is per site and can reach 8x, so a patch built
      // at true scale would sit at a visibly different vertical scale from
      // the base square it overlays instead of continuing its surface.
      final proj = seascapeProjection(base.axisInputs);
      final sceneInput = _PatchSceneInput(
        grid: patchGrid,
        center: center,
        projection: proj,
        appearance: appearance,
        imageryFrame: base.imagery?.frame,
        displayUnitInMeters: depthUnit == DepthUnit.feet ? 0.3048 : 1.0,
        depthSymbol: depthUnit.symbol,
      );
      // Mirrors the base terrain build's isolate offload (siteSeascapeProvider
      // above): a patch grid is capped at 120x120 (BathymetryRepository.
      // maxGridDim) = 14400 cells, well past _isolateCellThreshold, so
      // building it synchronously on the UI isolate would jank every zoom
      // settle. Contour marching and the wall-highlight scan run in the same
      // isolate call, for the same reason.
      final patchLayers =
          patchGrid.rows * patchGrid.cols > _isolateCellThreshold
          ? await compute(_buildPatchLayers, sceneInput)
          : _buildPatchLayers(sceneInput);

      // The finest stage, whichever enum value that currently is (not
      // hardcoded to `fine`): a future stage added beyond today's
      // `superFine` should inherit this check automatically instead of
      // silently never flagging the limit the way `superFine` itself did
      // when this was pinned to `fine` before it existed.
      final detailLimitReached =
          request.stage == BathymetryLodStage.values.last &&
          patchGrid.resolutionMeters >=
              base.resolutionMeters * _detailLimitResolutionRatio;

      return SiteSeascapePatchLayer(
        layers: patchLayers,
        grid: patchGrid,
        stage: request.stage,
        detailLimitReached: detailLimitReached,
      );
    });

/// Which kind of entity [siteActivePathOverlayProvider] is placing.
enum PathOverlaySource { dive, navTrack }

/// Request key for [siteActivePathOverlayProvider]: the site providing the
/// terrain/projection, the dive or route providing the path, and which of
/// the two [pathId] refers to.
typedef SiteActivePathOverlayRequest = ({
  String siteId,
  String pathId,
  PathOverlaySource source,
  bool isolatePaths,
});

/// One dive's or route's path, whatever it is drawn over: [pathId] is a dive
/// or a route, as [source] says.
typedef ActivePathRef = ({String pathId, PathOverlaySource source});

/// The one dive's or route's own path and where it starts, plus whether the
/// dive has a linked route to switch to: the part of the played-back path
/// that does not depend on how a renderer projects it. Shared by
/// [siteActivePathOverlayProvider] (the seascape) and the lake renderer.
///
/// [hasLinkedRoute]: the dive case's "show measured route" toggle only
/// makes sense when a linked route actually exists to switch to. Always
/// false for [PathOverlaySource.navTrack] -- a route IS the recorded path,
/// there is no alternative to toggle.
final siteActivePathSourceProvider = FutureProvider.autoDispose
    .family<
      ({ReckonedPath path, GeoPoint? anchorPoint, bool hasLinkedRoute})?,
      ActivePathRef
    >((ref, request) async {
      ReckonedPath? path;
      GeoPoint? anchorPoint;
      var hasLinkedRoute = false;
      switch (request.source) {
        case PathOverlaySource.dive:
          path = await ref.watch(
            spatialReckonedPathProvider(request.pathId).future,
          );
          if (path == null || path.points.length < 2) return null;
          final route = await ref.watch(
            primaryNavTrackForDiveProvider(request.pathId).future,
          );
          // Mirrors spatialReckonedPathProvider's own check (spatial_
          // providers.dart): the raw sample count is not enough, the
          // adapter truncates to the active underwater/surfaceReckoned
          // range and can legitimately adapt down to fewer than two
          // points even when the raw route has plenty. Checking
          // route.points.length alone would show the toggle for a route
          // that silently has no effect when switched on.
          // A measured path already IS the adapted route, so only a
          // dead-reckoned one (route toggled off, or too short) needs the
          // adapter run again to tell the two apart.
          hasLinkedRoute =
              route != null &&
              (path.provenance == PathProvenance.measured ||
                  NavTrackPathAdapter.toReckonedPath(route).points.length >= 2);
          final dive = await ref.watch(diveProvider(request.pathId).future);
          anchorPoint = _divePathAnchor(
            path,
            routeAnchor: route?.anchor,
            entry: dive?.entryLocation,
          );
        case PathOverlaySource.navTrack:
          final track = await ref.watch(
            navTrackWithMarkersProvider(request.pathId).future,
          );
          if (track == null || track.points.length < 2) return null;
          path = NavTrackPathAdapter.toReckonedPath(track);
          if (path.points.length < 2) return null;
          anchorPoint = track.anchor;
      }
      return (
        path: path,
        anchorPoint: anchorPoint,
        hasLinkedRoute: hasLinkedRoute,
      );
    });

/// Where a dive without a site to place it at starts (issue #6203): the
/// start of the path shown, which is the linked route's own while that is
/// drawn, and the dive's GPS entry otherwise. Null without either.
final divePositionProvider = FutureProvider.autoDispose
    .family<GeoPoint?, String>((ref, diveId) async {
      final path = await ref.watch(spatialReckonedPathProvider(diveId).future);
      if (path?.provenance == PathProvenance.measured) {
        final route = await ref.watch(
          primaryNavTrackForDiveProvider(diveId).future,
        );
        if (route?.anchor case final start?) return start;
      }
      return (await ref.watch(diveProvider(diveId).future))?.entryLocation;
    });

/// The one dive's or route's path that `SiteTerrainPane` is playing back on
/// top of the site scene, placed with the SAME projection as the site's own
/// terrain (reconstructed from [SiteSeascapeReady.axisInputs], exactly how
/// [siteSeascapePatchLayerProvider] above reconstructs it for the LOD patch)
/// -- never the path's own, differently-scaled projection, or the path would
/// land in the wrong place relative to the site's terrain and markers.
///
/// Also reports [hasLinkedRoute] (see [siteActivePathSourceProvider]).
final siteActivePathOverlayProvider = FutureProvider.autoDispose
    .family<
      ({SiteActivePathOverlay overlay, bool hasLinkedRoute})?,
      SiteActivePathOverlayRequest
    >((ref, request) async {
      // Matches whichever SiteSeascapeRequest.isolatePaths SiteTerrainPane's
      // own base-scene watch is using -- see siteSeascapePatchLayerProvider
      // above for why.
      final base = await ref.watch(
        siteSeascapeProvider((
          siteId: request.siteId,
          isolatePaths: request.isolatePaths,
        )).future,
      );
      if (base is! SiteSeascapeReady) return null;

      final site = await ref.watch(siteProvider(request.siteId).future);
      final center = site?.location;
      if (center == null) return null;

      final source = await ref.watch(
        siteActivePathSourceProvider((
          pathId: request.pathId,
          source: request.source,
        )).future,
      );
      if (source == null) return null;

      final proj = seascapeProjection(base.axisInputs);
      final anchorPoint = source.anchorPoint;
      final anchor = anchorPoint == null
          ? (east: 0.0, north: 0.0)
          : enuOffsetMeters(center, anchorPoint);
      final overlay = buildSiteActivePathOverlay(
        path: source.path,
        anchor: anchor,
        projection: proj,
      );
      if (overlay == null) return null;
      return (overlay: overlay, hasLinkedRoute: source.hasLinkedRoute);
    });
