import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// Where the first view of a lake stands while its terrain streams in.
enum FirstViewState {
  /// Nothing to show yet: the lake map keeps its spinner.
  loading,

  /// Terrain is on screen, or every wanted tile has answered and none has
  /// anything to draw, so the view is ready.
  drawn,

  /// Nothing drawn and the tiles it waits for keep failing: the archive is
  /// most likely out of reach, and the diver is told so with a retry.
  stalled,
}

/// How many failed fetches of one tile, each after its own network
/// retries, count as out of reach: a single failure is often a hiccup the
/// next attempt (one second later) gets past.
const int kFirstViewStallFailures = 2;

/// Decides [FirstViewState] from what the terrain streamer knows: whether
/// any tile is drawn, the tiles the camera wants ([roots] included once the
/// first selection ran), which of them have an answer (with or without a
/// mesh), and how often each failed.
///
/// Answered roots alone are not enough: a root can hold data too thin to
/// draw while the finer tiles that draw it are still on their way, and the
/// view would be called ready over a blank scene.
FirstViewState firstViewState({
  required bool anyDrawn,
  required List<TileId> roots,
  required Set<TileId> wanted,
  required bool Function(TileId id) answered,
  required int Function(TileId id) failures,
}) {
  if (anyDrawn) return FirstViewState.drawn;
  final open = {
    for (final id in {...roots, ...wanted})
      if (!answered(id)) id,
  };
  if (open.isEmpty) return FirstViewState.drawn;
  bool stuck(TileId id) => failures(id) >= kFirstViewStallFailures;
  // One root out of reach is enough; of the finer tiles, all still missing.
  if (roots.any((id) => open.contains(id) && stuck(id)) || open.every(stuck)) {
    return FirstViewState.stalled;
  }
  return FirstViewState.loading;
}
