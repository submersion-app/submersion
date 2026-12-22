import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

const _log = LoggerService('lakeTerrain');

/// Reads the bytes of an archive tile, null where the archive has none.
typedef TileBytesReader = Future<Uint8List?> Function(int z, int x, int y);

/// Drops the cached bytes of an archive tile, so the next read of it goes
/// back to the archive.
typedef TileForgetter = Future<void> Function(int z, int x, int y);

/// The bytes read for a tile were no image. They have been dropped, so
/// reading the tile again may well work.
class DamagedTileException implements Exception {
  const DamagedTileException(this.id);

  final TileId id;

  @override
  String toString() => 'lake tile $id would not decode';
}

/// Reads and decodes the archive tiles of one lake for the 3D view.
///
/// A damaged tile is not the same as one the archive does not have: its
/// bytes would stay in the tile cache and leave a hole in the lake on every
/// visit. So it is dropped and the read fails, for the caller to try again,
/// as the lake's depth source does (`LakePackSource`). Bytes still damaged
/// when read afresh are bad in the archive itself, or in an offline copy,
/// which no drop reaches: the tile is then left out as no data.
class TerrainTileReader {
  TerrainTileReader({
    required this.read,
    required this.forget,
    this.decode = decodeTileWithPlatformCodec,
  });

  final TileBytesReader read;
  final TileForgetter forget;
  final Future<DecodedTile?> Function(Uint8List bytes) decode;

  /// Tiles dropped as damaged and not decoded since.
  final Set<TileId> _dropped = {};

  /// The decoded tile, or null where the lake has no data. Throws what the
  /// read throws, and a [DamagedTileException] for bytes worth reading again.
  Future<DecodedTile?> tile(TileId id) async {
    // Taken before the read: one already on its way when the tile was
    // dropped may still bring the old bytes.
    final readAfresh = _dropped.contains(id);
    final bytes = await read(id.z, id.x, id.y);
    if (bytes == null) return null;
    final decoded = await decode(bytes);
    if (decoded != null) {
      // Damage found later is news again.
      _dropped.remove(id);
      return decoded;
    }
    if (readAfresh) {
      _log.warning('Lake tile $id is damaged in the archive; left out');
      return null;
    }
    try {
      await forget(id.z, id.x, id.y);
    } on Object catch (e) {
      _log.warning('Could not drop a damaged lake tile', error: e);
    }
    _dropped.add(id);
    throw DamagedTileException(id);
  }
}

/// Decodes tile bytes with the platform codec (WebP in 4 to 10 ms on a
/// phone in the spike, far faster than pure Dart). Returns null for bytes
/// that are no image or not square.
Future<DecodedTile?> decodeTileWithPlatformCodec(Uint8List bytes) async {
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
