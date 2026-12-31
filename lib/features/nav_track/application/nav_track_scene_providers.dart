import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/data/terrain_imagery_service.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/presentation/terrain_imagery_providers.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/application/spatial_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_data_retention.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/nav_track/domain/nav_track_path_adapter.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_preview_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Where a route without a site to place it at starts (issue #6204): the
/// start point set on its alignment page. Null for a route without one, and
/// for one without a path to draw there.
final navTrackPositionProvider = FutureProvider.autoDispose
    .family<GeoPoint?, String>(
      (ref, trackId) async => (await ref.watch(
        siteActivePathSourceProvider((
          pathId: trackId,
          source: PathOverlaySource.navTrack,
        )).future,
      ))?.anchorPoint,
    );

/// The standalone route seascape (spec
/// 2026-09-10-underwater-nav-track-design.md, "Route seascape"): a route's
/// own 3D view, with no dive required.
///
/// Mirrors `spatialGeometryProvider`'s `buildWithFrame` call (dive_3d's
/// `spatial_providers.dart`) so the two scenes render with the same terrain
/// and path geometry rules; real terrain from `bathymetryGridProvider` when
/// the route is anchored, else the synthesized fallback (null grid) the
/// dive scene already falls back to when it has no coordinates.
final navTrackSceneProvider = FutureProvider.autoDispose
    .family<SpatialSceneResult?, String>((ref, trackId) async {
      retainDiveData(ref);
      // A correction held in a sitting, while one is shown (issue #4527).
      final route = await ref.watch(navTrackShownIn3dProvider(trackId).future);
      if (route == null || route.points.length < 2) return null;

      final path = NavTrackPathAdapter.toReckonedPath(route);
      if (path.points.length < 2) return null;

      final anchor = route.anchor;
      BathymetryGrid? grid;
      if (anchor != null) {
        grid = await ref.watch(
          bathymetryGridProvider(BathymetryRepository.quantize(anchor)).future,
        );
      }

      final appearance = ref.watch(
        settingsProvider.select((s) => s.seascapeAppearance.forGeometry),
      );
      final depthUnit = ref.watch(settingsProvider.select((s) => s.depthUnit));

      // Imagery drape, as in the dive scene: depth colors render while the
      // mosaic loads and the scene rebuilds when it lands.
      TerrainImagery? imagery;
      if (appearance.surfaceMode != SeascapeSurfaceMode.depth &&
          grid != null &&
          anchor != null) {
        final mapStyle = ref.watch(settingsProvider.select((s) => s.mapStyle));
        final cell = BathymetryRepository.quantize(anchor);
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

      // Routes can run to kMaxNavTrackPointCount samples, so this goes
      // through the same off-isolate threshold as the dive scene.
      final built = await buildSpatialScene((
        path: path,
        siteMaxDepth: null,
        grid: grid,
        gridCenter: grid == null ? null : anchor,
        pathAnchor: (east: 0.0, north: 0.0),
        appearance: appearance,
        displayUnitInMeters: depthUnit == DepthUnit.feet ? 0.3048 : 1.0,
        depthSymbol: depthUnit.symbol,
        imageryFrame: imagery?.frame,
      ));

      return SpatialSceneResult(
        scene: built.scene,
        bathymetrySourceId: grid?.sourceId,
        bathymetryResolutionMeters: grid?.resolutionMeters,
        axisInputs: built.frame,
        grid: grid,
        contourLabels: built.contourLabels,
        imagery: imagery,
        pathProvenance: path.provenance,
        pathSourceLabel: path.sourceLabel,
      );
    });
