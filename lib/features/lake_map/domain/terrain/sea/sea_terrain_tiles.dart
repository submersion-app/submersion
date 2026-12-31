import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_patches.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_tile.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_tile_source.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// The tiles of a place at sea, for one view: cut from the depth grids the
/// view holds, which start with the place's own square and grow around
/// where the camera looks (see [SeaSquares]), and from the sharper patches
/// around the place itself that load once the camera is close (see
/// [SeaPatches]).
///
/// A tile is cut from the grids held when it is asked for. A grid that
/// arrives or goes later is reported through [takeChanged], and the tiles
/// under it are cut again.
class SeaTerrainTiles extends TerrainTileSource {
  SeaTerrainTiles({
    required SeaCell home,
    required this.homeBox,
    required this.rootZoom,
    required SeaSquareLoader load,
    required SeaLattice lattice,
    required Duration settle,
    required int maxInFlight,
    required SeaCell place,
    required List<SeaPatchStage> patchStages,
    required SeaPatchLoader loadPatch,
    required bool Function(String sourceId) sharpens,
    this.pixels = kSeaTilePixels,
    this.onSources,
  }) {
    void changed() {
      _roots = null;
      _reportSources();
      onChanged?.call();
    }

    _squares = SeaSquares(
      home: home,
      load: load,
      lattice: lattice,
      settle: settle,
      maxInFlight: maxInFlight,
      // A view opens looking at its place.
      start: place,
      onChanged: () {
        // The own square may be what a patch was waiting for.
        _patches.ownGridChanged();
        changed();
      },
    );
    _patches = SeaPatches(
      place: place,
      stages: patchStages,
      load: loadPatch,
      settle: settle,
      ownGrid: () => _squares.ownGrid,
      sharpens: sharpens,
      onChanged: changed,
    );
  }

  /// The box the place's own square is expected to fill. Its tiles are
  /// roots from the start, so the view has something to wait for.
  final LakeBbox homeBox;
  final int rootZoom;

  /// Pixels along a tile's edge, its border not counted.
  final int pixels;

  /// Told the bathymetry sources of the grids held whenever they change,
  /// for the credit; and none once the source is closed.
  final void Function(Set<String> sourceIds)? onSources;
  Set<String> _sources = const {};

  late final SeaSquares _squares;
  late final SeaPatches _patches;
  List<TileId>? _roots;
  bool _closed = false;

  /// The own square's state when [takeChanged] last reported.
  SeaHomeState _homeReported = SeaHomeState.pending;

  /// The last cut asked for, which the next one follows.
  Future<void> _lastCut = Future.value();

  /// Every grid to draw: the squares, then the patches.
  List<SeaGrid> get _held => [..._squares.held, ..._patches.held];

  @override
  bool get loading => _squares.loading || _patches.loading;

  void _reportSources() {
    final now = _closed
        ? const <String>{}
        : {for (final grid in _held) grid.sourceId};
    if (now.length == _sources.length && now.containsAll(_sources)) return;
    _sources = now;
    onSources?.call(now);
  }

  /// The tiles under the place's own box and under every grid held, the
  /// place's first.
  @override
  List<TileId> get roots => _roots ??= List.unmodifiable(<TileId>{
    ..._tilesUnder(homeBox),
    for (final grid in _held) ..._tilesUnder(grid.footprint),
  });

  List<TileId> _tilesUnder(LakeBbox box) =>
      tilesCovering(box.west, box.south, box.east, box.north, rootZoom);

  /// [box] with a root tile's pixel added on every side: a tile's border
  /// pixels lie outside it, so a grid that ends just short of a tile still
  /// shapes its edge.
  LakeBbox _reach(LakeBbox box) {
    final pixel = 360 / ((1 << rootZoom) * pixels);
    return LakeBbox(
      west: box.west - pixel,
      south: box.south - pixel,
      east: box.east + pixel,
      north: box.north + pixel,
    );
  }

  /// The boxes of the grids that came or went, and the place's own box
  /// when its square turned out to be out of reach or without water: the
  /// tiles there were waiting to hear, or were cut on another footing.
  @override
  List<LakeBbox> takeChanged() {
    final home = _squares.homeState;
    final heard = home != _homeReported && home != SeaHomeState.held;
    _homeReported = home;
    return [
      for (final box in _squares.takeChanged()) _reach(box),
      for (final box in _patches.takeChanged()) _reach(box),
      if (heard) _reach(homeBox),
    ];
  }

  /// A tile is worth splitting while a grid under it has cells finer than
  /// the tile's mesh. So a place on coarse data never loads the deep levels
  /// a patch would fill, however close the camera comes.
  @override
  bool finerThan(TileId id) => _held.any(
    (grid) => grid.finestZoom > id.z && tileMeets(id, grid.footprint),
  );

  /// Completes when it is this cut's turn: one turn of the event loop
  /// after the cut before it. A cut takes a few milliseconds on the UI
  /// isolate, and a view asks for several tiles in one frame; in turns, no
  /// frame waits for more than one.
  Future<void> _turnToCut() =>
      _lastCut = _lastCut.then((_) => Future<void>.delayed(Duration.zero));

  /// The tile cut from the grids held now. Where they give nothing, a tile
  /// in the place's own box waits for the answer to a request for that
  /// square that is under way, fails while the square has no definite
  /// answer and none is on its way (to be asked for again), and is empty
  /// once the square is known. Any other tile is empty at once.
  ///
  /// So a tile fails once for each failed request for the square, and the
  /// view's count of a tile's failures is a count of real attempts.
  @override
  Future<DecodedTile?> decode(TileId id) async {
    while (true) {
      if (_closed) throw StateError('the sea terrain is closed');
      if (_gridsUnder(id).isNotEmpty) {
        await _turnToCut();
        if (_closed) throw StateError('the sea terrain is closed');
      }
      // Gathered after the wait: a grid may have come or gone meanwhile.
      final tile = seaTileFrom(id, _gridsUnder(id), pixels: pixels);
      if (tile != null || !tileMeets(id, homeBox)) return tile;
      final asking = _squares.homeAsking;
      if (asking != null) {
        await asking;
        continue;
      }
      if (_squares.homeState == SeaHomeState.failed) {
        throw StateError('the depth grid of this place is out of reach');
      }
      return null;
    }
  }

  List<SeaGrid> _gridsUnder(TileId id) => [
    for (final grid in _held)
      if (tileMeets(id, _reach(grid.footprint))) grid,
  ];

  @override
  void lookAt({
    required double latitude,
    required double longitude,
    required double rangeMeters,
  }) {
    _squares.lookAt(latitude: latitude, longitude: longitude);
    _patches.lookAt(
      latitude: latitude,
      longitude: longitude,
      rangeMeters: rangeMeters,
    );
  }

  /// Nothing to let go of: tiles are cut anew from the grids, not kept.
  @override
  void clear() {}

  @override
  void close() {
    _closed = true;
    _squares.close();
    _patches.close();
    _reportSources();
  }
}
