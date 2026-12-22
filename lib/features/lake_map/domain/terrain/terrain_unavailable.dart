import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// Whether a terrain can draw nothing and has nothing left to wait for:
/// nothing [drawn], and every root tile either holds no data or [failed] at
/// its last try (it is retried meanwhile). A root that is loaded, still
/// loading or not asked for yet keeps the terrain waiting.
bool terrainUnavailable({
  required Iterable<TileId> roots,
  required TileState Function(TileId id) stateOf,
  required bool Function(TileId id) failed,
  required bool drawn,
}) {
  if (drawn) return false;
  for (final root in roots) {
    if (stateOf(root) == TileState.empty) continue;
    // Loaded (drawn next frame), still loading, or not asked for yet.
    if (!failed(root)) return false;
  }
  return true;
}
