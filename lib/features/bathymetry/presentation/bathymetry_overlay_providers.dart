import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/features/bathymetry/domain/map_contour_levels.dart';
import 'package:submersion/features/bathymetry/domain/map_depth_square.dart';
import 'package:submersion/features/bathymetry/presentation/bathymetry_overlay_image.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

export 'package:submersion/features/bathymetry/domain/map_depth_square.dart';

/// The parts of the diver's seascape appearance the map's depth picture
/// uses. Selected as one value so the toggle itself, the wall threshold, the
/// surface mode and the 3D overlays never re-render a square.
SeascapeAppearance _mapAppearance(AppSettings s) =>
    s.seascapeAppearance.forGeometry.copyWith(
      mapDepthOverlay: false,
      wallAngleDeg: 0,
      surfaceMode: SeascapeSurfaceMode.depth,
    );

Future<BathymetryOverlayData?> _renderSquare(
  Ref ref,
  ({double lat, double lon}) cell, {
  required LatLngBounds clip,
}) async {
  final grid = await ref.watch(mapBathymetryGridProvider(cell).future);
  if (grid == null) return null;
  final appearance = ref.watch(settingsProvider.select(_mapAppearance));
  final depthUnit = ref.watch(settingsProvider.select((s) => s.depthUnit));
  final scale = mapDepthScaleMeters(appearance);
  return buildBathymetryOverlay(
    grid: grid,
    appearance: appearance,
    rampMaxMeters: scale,
    levels: mapContourLevels(
      scaleMaxMeters: scale,
      gridMaxDepthMeters: grid.maxDepthMeters,
      displayUnitInMeters: depthUnit == DepthUnit.feet ? 0.3048 : 1.0,
      depthSymbol: depthUnit.symbol,
      appearance: appearance,
    ),
    clip: clip,
  );
}

/// One lattice square of the map's view-following depth layer, cut to its
/// tile. Disposed once it leaves the screen, so the squares a diver has
/// panned over do not pile up in memory; panning back renders again from
/// the local grid cache.
final mapDepthSquareProvider = FutureProvider.autoDispose
    .family<BathymetryOverlayData?, MapDepthSquare>(
      (ref, square) => _renderSquare(ref, square.cell, clip: square.clip),
    );
