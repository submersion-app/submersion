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

/// A tile's bytes (null where the archive has none) and the revision
/// ([LakePackAsset.revision]) of the archive they came from.
typedef LakeTileRead = ({Uint8List? bytes, String revision});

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

  /// Lakes whose files are being changed ([whileClosed]), by water id: reads
  /// of them wait until the change is done.
  final Map<String, Future<void>> _paused = {};

  /// Removals in progress, by water id: readers opened meanwhile read over
  /// the network, not the offline copy being deleted.
  final Map<String, int> _removing = {};

  /// Set by [close], at once: a read that resumes afterwards opens nothing.
  bool _closed = false;

  /// The tile's bytes (WebP, Terrarium-encoded elevation), or null when the
  /// archive has no tile there. Throws [RangeReadException] or
  /// [PmTilesException] when the archive cannot be read.
  Future<Uint8List?> tile(LakeWater water, int z, int x, int y) async =>
      (await tileWithRevision(water, z, x, y)).bytes;

  /// [tile], with the revision of the archive the bytes come from: the
  /// current one for cached and network tiles, an older one where an
  /// outdated offline copy still serves the lake.
  Future<LakeTileRead> tileWithRevision(
    LakeWater water,
    int z,
    int x,
    int y,
  ) async {
    // The cache only holds network tiles, which are the current revision.
    final cached = await cache.get(water, z, x, y);
    // An empty entry: the archive has no tile there.
    if (cached != null) {
      return (
        bytes: cached.isEmpty ? null : cached,
        revision: water.asset.revision,
      );
    }
    final paused = _paused[water.id];
    if (paused != null) await paused;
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
    return (bytes: bytes, revision: open.revision);
  }

  /// [water] as its tiles are read: the older offline copy where that still
  /// serves the lake, with its own zoom range, else [water] itself.
  Future<LakeWater> servedAs(LakeWater water) async {
    final paused = _paused[water.id];
    if (paused != null) await paused;
    return await _copyFor(water) ?? water;
  }

  /// The water whose offline copy serves [water]. An older revision still
  /// beats the network: it is there without a connection, and the settings
  /// offer the update. None during a removal: the copy being deleted must not
  /// be opened again.
  Future<LakeWater?> _copyFor(LakeWater water) async =>
      _removing.containsKey(water.id) ? null : await offline?.copyFor(water);

  /// Drops [water]'s cached tile at z/x/y, one that would not decode, so
  /// the next read fetches it again instead of serving the bad bytes.
  Future<void> forget(LakeWater water, int z, int x, int y) =>
      cache.remove(water, z, x, y);

  /// The archive header of [water] (zoom range, bounds).
  Future<PmTilesHeader> header(LakeWater water) async {
    final paused = _paused[water.id];
    if (paused != null) await paused;
    return (await _reader(water)).reader.header;
  }

  /// Drops the open reader of [water], so the next read picks up a new
  /// offline copy. Remove an offline copy with [removeOffline] instead,
  /// which closes the readers before deleting.
  Future<void> reopen(LakeWater water) async {
    final open = _readers.remove(_key(water));
    if (open != null) await _closeQuietly(open);
  }

  /// Runs [change] (removing or replacing [water]'s offline files) with no
  /// reader of that lake open, in any revision. Reads that start meanwhile
  /// wait for it, so none reopens a file being deleted, which on Windows
  /// would keep it on disk.
  Future<void> whileClosed(
    LakeWater water,
    Future<void> Function() change,
  ) async {
    final previous = _paused[water.id];
    final done = Completer<void>();
    _paused[water.id] = done.future;
    try {
      await previous;
      final keys = [
        for (final k in _readers.keys)
          if (k.startsWith('${water.id}@')) k,
      ];
      for (final k in keys) {
        // A reader that failed to open meanwhile has removed its own key.
        final open = _readers.remove(k);
        if (open != null) await _closeQuietly(open);
      }
      await change();
    } finally {
      if (identical(_paused[water.id], done.future)) _paused.remove(water.id);
      done.complete();
    }
  }

  /// Downloads [water], a water of [manifest], for offline use (see
  /// [LakeOfflineStore.download]) and moves reading over to the copy: the
  /// lake's reader of this revision is closed if it reads over the network
  /// or from an older revision's copy, and its readers of other revisions' copies are closed before their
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
      // This revision's reader stays only on its own copy: one on the
      // network, or on an older revision's copy (which serves the lake until
      // it is updated, see [_openReader]), moves over to the new file.
      final drop = k == current
          ? !open.local || open.revision != water.asset.revision
          : open.local;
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
  Future<void> removeOffline(LakeWater water) async {
    final store = offline;
    if (store == null) return;
    final id = water.id;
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
      await store.remove(water);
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
    final copy = await _copyFor(water);
    final file = copy == null ? null : await offline?.fileFor(copy);
    final source = file != null
        ? FileRangeSource(file)
        : _remote(water.asset.url);
    try {
      return _Open(
        await PmTilesReader.open(source),
        local: file != null,
        revision: (file == null ? water : copy ?? water).asset.revision,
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

  /// The revision of the archive read.
  final String revision;
}
