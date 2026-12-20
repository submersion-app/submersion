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
  Future<Uint8List?> tile(LakeWater water, int z, int x, int y) async =>
      (await tileWithRevision(water, z, x, y)).bytes;

  /// [tile], with the revision of the archive the answer comes from (see
  /// [revisionOf]): the manifest's current one, or that of an older offline
  /// copy still serving the lake (see [_openReader]).
  Future<({Uint8List? bytes, String revision})> tileWithRevision(
    LakeWater water,
    int z,
    int x,
    int y,
  ) async {
    final cached = await cache.get(water, z, x, y);
    if (cached != null) return (bytes: cached, revision: revisionOf(water));
    final open = await _reader(water);
    final bytes = await open.reader.tile(z, x, y);
    if (bytes != null && !open.local) {
      // Not awaited: the write queues behind earlier ones and behind
      // eviction passes over the whole cache, which must not hold up the
      // terrain or a depth grid.
      cache
          .put(water, z, x, y, bytes)
          .catchError(
            (Object e) => _log.warning('Lake tile not cached', error: e),
          )
          .ignore();
    }
    return (bytes: bytes, revision: open.revision);
  }

  /// The revision of [water]'s current archive: the start of its SHA-256,
  /// as the cache folders and offline file names carry it.
  static String revisionOf(LakeWater water) =>
      water.asset.sha256.substring(0, 12);

  /// The archive header of [water] (zoom range, bounds).
  Future<PmTilesHeader> header(LakeWater water) async =>
      (await _reader(water)).reader.header;

  /// Drops the open reader of [water], so the next read picks up a new
  /// offline copy or its removal.
  Future<void> reopen(LakeWater water) async {
    final open = _readers.remove(_key(water));
    if (open != null) await _closeQuietly(open);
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
    // An older offline revision still beats the network: it is there without
    // a connection, and the settings offer the update.
    final File? file = await offline?.anyFileFor(water);
    final source = file != null
        ? FileRangeSource(file)
        : _remote(water.asset.url);
    try {
      return _Open(
        await PmTilesReader.open(source),
        local: file != null,
        revision:
            (file == null ? null : LakeOfflineStore.revisionOfFile(file)) ??
            revisionOf(water),
      );
    } on Object {
      await source.close(); // its HTTP client, or its file handle
      rethrow;
    }
  }
}

class _Open {
  const _Open(this.reader, {required this.local, required this.revision});

  final PmTilesReader reader;
  final bool local;

  /// The revision of the archive [reader] reads (see
  /// [LakeTileRepository.revisionOf]).
  final String revision;
}
