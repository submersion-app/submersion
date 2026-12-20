import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/pmtiles_reader.dart';
import 'package:submersion/features/lake_map/data/tiles/range_source.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

const _log = LoggerService('lakeTileRepository');

/// Opens a byte source for a remote archive; tests replace it.
typedef RemoteSourceFactory = RangeSource Function(Uri url);

/// The tiles of the lake pack's waters: from the disk cache, else from an
/// offline copy of the lake, else over the network (and then cached).
///
/// One reader per water stays open, so its directories are read once.
class LakeTileRepository {
  LakeTileRepository({
    required this.cache,
    this.offline,
    RemoteSourceFactory? remote,
  }) : _remote = remote ?? HttpRangeSource.new;

  final LakeTileCache cache;

  /// Offline copies; null where the device cannot keep any.
  final LakeOfflineStore? offline;
  final RemoteSourceFactory _remote;
  final Map<String, Future<_Open>> _readers = {};

  /// The tile's bytes (WebP, Terrarium-encoded elevation), or null when the
  /// archive has no tile there. Throws [RangeReadException] or
  /// [PmTilesException] when the archive cannot be read.
  Future<Uint8List?> tile(LakeWater water, int z, int x, int y) async {
    final cached = await cache.get(water, z, x, y);
    if (cached != null) return cached;
    final open = await _reader(water);
    final bytes = await open.reader.tile(z, x, y);
    if (bytes != null && !open.local) {
      // Not awaited: the cache serves the tile at once, and the reader must
      // not wait for this write and every write queued before it.
      unawaited(
        cache
            .put(water, z, x, y, bytes)
            .catchError(
              (Object e) =>
                  _log.warning('Could not cache a lake tile', error: e),
            ),
      );
    }
    return bytes;
  }

  /// The archive header of [water] (zoom range, bounds).
  Future<PmTilesHeader> header(LakeWater water) async =>
      (await _reader(water)).reader.header;

  /// Drops the open reader of [water], so the next read picks up a new
  /// offline copy. Remove an offline copy with [removeOffline] instead,
  /// which closes the readers before deleting.
  Future<void> reopen(LakeWater water) async {
    final open = _readers.remove(_key(water));
    if (open != null) await _closeQuietly(open);
  }

  /// Removes [water]'s offline copy (every revision). Its readers are closed
  /// first: Windows cannot delete an archive that is open, and a reader left
  /// on a removed file would go on reading it. Throws
  /// [LakeDownloadException] when a file could not be deleted.
  Future<void> removeOffline(LakeWater water) async {
    final store = offline;
    if (store == null) return;
    final ours = [
      for (final k in _readers.keys)
        if (k.startsWith('${water.id}@')) k,
    ];
    for (final k in ours) {
      await _closeQuietly(_readers.remove(k)!);
    }
    await store.remove(water);
  }

  Future<void> close() async {
    final all = [..._readers.values];
    _readers.clear();
    for (final open in all) {
      await _closeQuietly(open);
    }
  }

  static Future<void> _closeQuietly(Future<_Open> open) async {
    try {
      await (await open).reader.close();
    } on Object {
      // It never opened, or closing failed: nothing more to release.
    }
  }

  /// Readers are per revision: a new release of a lake must not be read
  /// from the old archive (its tiles would be cached under the new one).
  static String _key(LakeWater water) => '${water.id}@${water.asset.sha256}';

  Future<_Open> _reader(LakeWater water) {
    final key = _key(water);
    final existing = _readers[key];
    if (existing != null) return existing;
    // An older revision of this lake is left behind: close it.
    final stale = [
      for (final k in _readers.keys)
        if (k.startsWith('${water.id}@')) k,
    ];
    for (final k in stale) {
      unawaited(_closeQuietly(_readers.remove(k)!));
    }
    final opening = _openReader(water);
    _readers[key] = opening;
    // A failed open is not kept, so the next read tries again.
    unawaited(
      opening.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_readers[key], opening)) _readers.remove(key);
        },
      ),
    );
    return opening;
  }

  Future<_Open> _openReader(LakeWater water) async {
    final File? file = await offline?.fileFor(water);
    final source = file != null
        ? FileRangeSource(file)
        : _remote(water.asset.url);
    try {
      return _Open(await PmTilesReader.open(source), local: file != null);
    } on Object {
      await source.close(); // its HTTP client, or its file handle
      rethrow;
    }
  }
}

class _Open {
  const _Open(this.reader, {required this.local});

  final PmTilesReader reader;
  final bool local;
}
