import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:submersion/features/lake_map/domain/terrain/terrain_tile_source.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// Reads the bytes of an archive tile, null where the archive has none.
typedef TileBytesReader = Future<Uint8List?> Function(int z, int x, int y);

/// Told of an archive tile whose bytes did not decode, so that whatever
/// cached them drops them.
typedef TileBytesRejected = Future<void> Function(int z, int x, int y);

/// Reads and decodes archive tiles, keeping the finest zoom's recent ones.
class ArchiveTileDecoder extends TerrainTileSource {
  ArchiveTileDecoder({
    required this.readTile,
    required this.rejectTile,
    required this.maxZoom,
    required this.roots,
  });

  /// The tiles over the archive's box at its coarsest zoom. They never
  /// change: an archive is whole from the start.
  @override
  final List<TileId> roots;

  final TileBytesReader readTile;
  final TileBytesRejected rejectTile;

  /// The archive's finest zoom.
  final int maxZoom;

  /// Decoded archive tiles at the finest zoom, kept so the virtual levels
  /// below it are cut without fetching and decoding again. Insertion-ordered
  /// LRU.
  final Map<TileId, Future<DecodedTile?>> _decoded = {};
  static const _maxDecoded = 32;

  /// The decoded tile, null only where the archive has none. Throws when it
  /// cannot be read or does not decode; the next call then reads it again.
  @override
  Future<DecodedTile?> decode(TileId id) {
    final cached = _decoded.remove(id);
    if (cached != null) {
      _decoded[id] = cached; // most recently used
      return cached;
    }
    final future = _decodeUncached(id);
    if (id.z == maxZoom) {
      _decoded[id] = future;
      // A failed read must not stay cached: the tile is tried again later.
      future.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_decoded[id], future)) _decoded.remove(id);
        },
      );
      while (_decoded.length > _maxDecoded) {
        _decoded.remove(_decoded.keys.first);
      }
    }
    return future;
  }

  /// Bytes the codec rejects throw instead of counting as "no tile", which
  /// left a permanent hole with no coarser stand-in. They are dropped from
  /// the tile cache first: it keeps bytes before anyone decodes them, so
  /// every retry would read the same bad ones again.
  Future<DecodedTile?> _decodeUncached(TileId id) async {
    final bytes = await readTile(id.z, id.x, id.y);
    if (bytes == null) return null;
    final decoded = await decodeWithPlatformCodec(bytes);
    if (decoded == null) {
      await rejectTile(id.z, id.x, id.y);
      throw StateError('lake tile $id did not decode');
    }
    return decoded;
  }

  @override
  void clear() => _decoded.clear();
}

/// Decodes tile bytes with the platform codec (WebP in 4 to 10 ms on a
/// phone in the spike, far faster than pure Dart). Returns null for bytes
/// that are no image or not square.
Future<DecodedTile?> decodeWithPlatformCodec(Uint8List bytes) async {
  final ui.Codec codec;
  try {
    codec = await ui.instantiateImageCodec(bytes);
  } on Object {
    return null;
  }
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      if (image.width != image.height || image.width < 1) return null;
      final data = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (data == null) return null;
      return DecodedTile(data.buffer.asUint8List(), image.width);
    } finally {
      image.dispose();
    }
  } on Object {
    return null;
  } finally {
    codec.dispose();
  }
}
