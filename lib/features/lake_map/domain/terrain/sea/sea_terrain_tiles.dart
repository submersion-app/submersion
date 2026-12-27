import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_tile.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_tile_source.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// The tiles of a place at sea, for one view: cut from the depth grids the
/// view holds, which start with the place's own square and grow around
/// where the camera looks (see [SeaSquares]).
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
    this.pixels = kSeaTilePixels,
  }) {
    _squares = SeaSquares(
      home: home,
      load: load,
      lattice: lattice,
      settle: settle,
      maxInFlight: maxInFlight,
      onChanged: () {
        _roots = null;
        onChanged?.call();
      },
    );
  }

  /// The box the place's own square is expected to fill. Its tiles are
  /// roots from the start, so the view has something to wait for.
  final LakeBbox homeBox;
  final int rootZoom;

  /// Pixels along a tile's edge, its border not counted.
  final int pixels;
  late final SeaSquares _squares;
  List<TileId>? _roots;
  bool _closed = false;

  /// The tiles under the place's own box and under every grid held, the
  /// place's first.
  @override
  List<TileId> get roots => _roots ??= List.unmodifiable(<TileId>{
    ..._tilesUnder(homeBox),
    for (final grid in _squares.held) ..._tilesUnder(grid.footprint),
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

  @override
  List<LakeBbox> takeChanged() => [
    for (final box in _squares.takeChanged()) _reach(box),
  ];

  /// The tile cut from the grids held now. Where they give nothing, a tile
  /// in the place's own box waits for that square's first answer, fails
  /// while the square has no definite one (to be asked for again), and is
  /// empty once the square is known. Any other tile is empty at once.
  @override
  Future<DecodedTile?> decode(TileId id) async {
    while (true) {
      if (_closed) throw StateError('the sea terrain is closed');
      final tile = seaTileFrom(id, [
        for (final grid in _squares.held)
          if (tileMeets(id, _reach(grid.footprint))) grid,
      ], pixels: pixels);
      if (tile != null || !tileMeets(id, homeBox)) return tile;
      switch (_squares.homeState) {
        case SeaHomeState.held || SeaHomeState.dry:
          return null;
        case SeaHomeState.failed:
          throw StateError('the depth grid of this place is out of reach');
        case SeaHomeState.pending:
          await _squares.homeAnswered;
      }
    }
  }

  @override
  void lookAt(double longitude, double latitude) =>
      _squares.lookAt(latitude, longitude);

  /// Nothing to let go of: tiles are cut anew from the grids, not kept.
  @override
  void clear() {}

  @override
  void close() {
    _closed = true;
    _squares.close();
  }
}
