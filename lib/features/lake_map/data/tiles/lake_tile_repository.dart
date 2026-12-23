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
/// One reader per revision of a water stays open, so its directories are
/// read once.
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

  /// Removals in progress, by water id: readers opened meanwhile read over
  /// the network, not the offline copy being deleted.
  final Map<String, int> _removing = {};

  /// Set by [close], at once: a read that resumes afterwards opens nothing.
  bool _closed = false;

  /// The tile's bytes (WebP, Terrarium-encoded elevation), or null when the
  /// archive has no tile there. Throws [RangeReadException] or
  /// [PmTilesException] when the archive cannot be read.
  Future<Uint8List?> tile(LakeWater water, int z, int x, int y) async {
    final cached = await cache.get(water, z, x, y);
    // An empty entry: the archive has no tile there.
    if (cached != null) return cached.isEmpty ? null : cached;
    final opening = _reader(water);
    var open = await opening;
    Uint8List? bytes;
    try {
      bytes = await open.reader.tile(z, x, y);
    } on ArchiveChangedException {
      // The pack replaced the archive under this reader, whose directories
      // point into the old file: read once more through a new reader.
      final key = _key(water);
      if (identical(_readers[key], opening)) _readers.remove(key);
      await _closeQuietly(opening);
      open = await _reader(water);
      bytes = await open.reader.tile(z, x, y);
    }
    if (!open.local) {
      // Not awaited: the cache serves the tile at once, and the reader must
      // not wait for this write and every write queued before it. A tile
      // the archive lacks is kept too (as an empty entry), so a later read,
      // offline included, does not ask the archive again.
      unawaited(
        cache
            .put(water, z, x, y, bytes ?? Uint8List(0))
            .catchError(
              (Object e) =>
                  _log.warning('Could not cache a lake tile', error: e),
            ),
      );
    }
    return bytes;
  }

  /// Drops [water]'s cached tile at z/x/y, one that would not decode, so
  /// the next read fetches it again instead of serving the bad bytes.
  Future<void> forget(LakeWater water, int z, int x, int y) =>
      cache.remove(water, z, x, y);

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

  /// Downloads [water], a water of [manifest], for offline use (see
  /// [LakeOfflineStore.download]) and moves reading over to the copy: the
  /// lake's reader of this revision is closed if it reads over the network,
  /// and its readers of other revisions' copies are closed before their
  /// files are removed. The store tries that removal itself, but Windows
  /// cannot delete an archive a reader holds open. Null where the device
  /// keeps no offline copies.
  Future<File?> downloadOffline(
    LakeWater water, {
    required LakePackManifest manifest,
    void Function(int received, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    final store = offline;
    if (store == null) return null;
    final file = await store.download(
      water,
      manifest: manifest,
      onProgress: onProgress,
      cancelled: cancelled,
    );
    final current = _key(water);
    final ours = [
      for (final k in _readers.keys)
        if (k.startsWith('${water.id}@')) k,
    ];
    for (final k in ours) {
      final opening = _readers[k];
      if (opening == null) continue;
      final open = await opening.then<_Open?>(
        (open) => open,
        onError: (Object _) => null,
      );
      if (open == null) continue;
      final drop = k == current ? !open.local : open.local;
      if (drop && identical(_readers[k], opening)) {
        _readers.remove(k);
        await _closeQuietly(opening);
      }
    }
    await store.removeStale(water);
    return file;
  }

  /// Removes [water]'s offline copy (every revision). Its readers are closed
  /// first: Windows cannot delete an archive that is open, and a reader left
  /// on a removed file would go on reading it. Throws
  /// [LakeDownloadException] when a file could not be deleted.
  ///
  /// The removal first waits for a running download of the lake to stop;
  /// a tile read meanwhile does not open the copy again.
  Future<void> removeOffline(LakeWater water) => removeOfflineLake(water.id);

  /// [removeOffline] for a lake known by its [id] alone, such as one whose
  /// stopped download outlived its place in the pack.
  Future<void> removeOfflineLake(String id) async {
    final store = offline;
    if (store == null) return;
    _removing[id] = (_removing[id] ?? 0) + 1;
    try {
      final ours = [
        for (final k in _readers.keys)
          if (k.startsWith('$id@')) k,
      ];
      for (final k in ours) {
        final open = _readers.remove(k);
        if (open != null) await _closeQuietly(open);
      }
      await store.removeLake(id);
    } finally {
      final left = _removing[id]! - 1;
      if (left == 0) {
        _removing.remove(id);
      } else {
        _removing[id] = left;
      }
    }
  }

  Future<void> close() async {
    _closed = true;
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
  /// Another revision's reader is not closed when this one opens: the
  /// downloaded revision (from the offline manifest) and the published one
  /// can be read at once, and closing one would fail its reads in flight.
  /// They are few, and [close] and [removeOffline] release them.
  static String _key(LakeWater water) => '${water.id}@${water.asset.sha256}';

  Future<_Open> _reader(LakeWater water) {
    if (_closed) {
      // Nothing would close a reader opened now.
      return Future.error(const RangeReadException('repository closed'));
    }
    final key = _key(water);
    final existing = _readers[key];
    if (existing != null) return existing;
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
    final File? file = _removing.containsKey(water.id)
        ? null
        : await offline?.fileFor(water);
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
