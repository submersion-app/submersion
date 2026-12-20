import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/pmtiles_reader.dart';
import 'package:submersion/features/lake_map/data/tiles/range_source.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// Opens a byte source for a remote archive; tests replace it.
typedef RemoteSourceFactory = RangeSource Function(Uri url);

/// A tile's bytes (null where the archive has none) and the revision
/// ([LakePackAsset.revision]) of the archive they came from.
typedef LakeTileRead = ({Uint8List? bytes, String revision});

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

  /// Lakes whose files are being changed ([whileClosed]), by water id: reads
  /// of them wait until the change is done.
  final Map<String, Future<void>> _paused = {};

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
    if (cached != null) return (bytes: cached, revision: water.asset.revision);
    final paused = _paused[water.id];
    if (paused != null) await paused;
    final open = await _reader(water);
    final bytes = await open.reader.tile(z, x, y);
    if (bytes != null && !open.local) {
      await cache.put(water, z, x, y, bytes);
    }
    return (bytes: bytes, revision: open.revision);
  }

  /// The archive header of [water] (zoom range, bounds).
  Future<PmTilesHeader> header(LakeWater water) async {
    final paused = _paused[water.id];
    if (paused != null) await paused;
    return (await _reader(water)).reader.header;
  }

  /// Drops the open reader of [water], so the next read picks up a new
  /// offline copy or its removal.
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
        await _closeQuietly(_readers.remove(k)!);
      }
      await change();
    } finally {
      if (identical(_paused[water.id], done.future)) _paused.remove(water.id);
      done.complete();
    }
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
            (file == null ? null : LakeOfflineStore.revisionOf(water, file)) ??
            water.asset.revision,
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
