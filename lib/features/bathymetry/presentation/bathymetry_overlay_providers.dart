import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/features/bathymetry/domain/map_contour_levels.dart';
import 'package:submersion/features/bathymetry/presentation/bathymetry_overlay_image.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// One square of the map's depth layer: the bathymetry [cell] it draws from
/// and the lattice tile ([clip]) it is cut to (issue #5356).
class MapDepthSquare {
  final ({double lat, double lon}) cell;
  final LatLngBounds clip;

  const MapDepthSquare({required this.cell, required this.clip});

  @override
  bool operator ==(Object other) =>
      other is MapDepthSquare &&
      other.cell == cell &&
      other.clip.southWest == clip.southWest &&
      other.clip.northEast == clip.northEast;

  @override
  int get hashCode => Object.hash(cell, clip.southWest, clip.northEast);
}

/// The parts of the diver's seascape appearance the map's depth picture
/// uses. Selected as one value so the toggle itself, the wall threshold and
/// the surface mode never re-render a square.
SeascapeAppearance _mapAppearance(AppSettings s) =>
    s.seascapeAppearance.copyWith(
      mapDepthOverlay: false,
      wallAngleDeg: 0,
      surfaceMode: SeascapeSurfaceMode.depth,
    );

Future<BathymetryOverlayData?> _renderSquare(
  Ref ref,
  ({double lat, double lon}) cell, {
  LatLngBounds? clip,
}) async {
  final grid = await ref.watch(bathymetryGridProvider(cell).future);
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

/// The depth picture of one whole bathymetry square, on the map's fixed
/// scale.
final bathymetryOverlayProvider =
    FutureProvider.family<BathymetryOverlayData?, ({double lat, double lon})>(
      (ref, cell) => _renderSquare(ref, cell),
    );

/// One lattice square of the map's view-following depth layer, cut to its
/// tile. Kept for the session like [bathymetryGridProvider], so panning back
/// over an area paints at once.
final mapDepthSquareProvider =
    FutureProvider.family<BathymetryOverlayData?, MapDepthSquare>(
      (ref, square) => _renderSquare(ref, square.cell, clip: square.clip),
    );
