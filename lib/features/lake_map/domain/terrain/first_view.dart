import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// Where the first view of a lake stands while its terrain streams in.
enum FirstViewState {
  /// Nothing to show yet: the lake map keeps its spinner.
  loading,

  /// Terrain is on screen, or every root tile has answered (some lakes have
  /// nothing at the coarsest level), so the view is ready.
  drawn,

  /// Nothing drawn and a root tile keeps failing: the archive is most
  /// likely out of reach, and the diver is told so with a retry.
  stalled,
}

/// How many failed fetches of one root tile, each after its own network
/// retries, count as out of reach: a single failure is often a hiccup the
/// next attempt (one second later) gets past.
const int kFirstViewStallFailures = 2;

/// Decides [FirstViewState] from what the terrain streamer knows: whether
/// any tile is drawn, which root tiles have an answer (loaded or empty),
/// and how often each failed.
FirstViewState firstViewState({
  required bool anyDrawn,
  required List<TileId> roots,
  required bool Function(TileId id) answered,
  required int Function(TileId id) failures,
}) {
  if (anyDrawn || roots.every(answered)) return FirstViewState.drawn;
  if (roots.any((id) => failures(id) >= kFirstViewStallFailures)) {
    return FirstViewState.stalled;
  }
  return FirstViewState.loading;
}
