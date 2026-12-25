import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

const _log = LoggerService('lakeTileCache');

/// Lake pack tiles fetched over the network, kept on disk so a lake seen
/// before opens without the network.
///
/// One file per tile under `<waterId>/<revision>/<z>/<x>/<y>`, the revision
/// being the start of the archive's SHA-256: a new release of a lake leaves
/// its old tiles unread until they are evicted. An empty file records a
/// tile that revision's archive does not have. When the files exceed
/// [budgetBytes], the least recently used ones go first (read time is kept
/// as the file's modification time).
class LakeTileCache {
  LakeTileCache(this.root, {this.budgetBytes = 256 * 1024 * 1024});

  final Directory root;
  final int budgetBytes;

  int? _total;
  Future<void> _work = Future.value();

  /// Tiles handed to [put] whose write has not finished, by path: [get]
  /// finds them at once, so a reader never waits for the disk.
  final Map<String, Uint8List> _pending = {};

  /// Tiles handed to [remove] whose file may still be there, by path, each
  /// with its latest removal: [get] does not read them from the disk. A
  /// later write that lands ends it, as does the deletion; one that fails
  /// leaves the tile hidden.
  final Map<String, Object> _hidden = {};

  File _file(LakeWater water, int z, int x, int y) =>
      File(p.join(root.path, water.id, water.asset.revision, '$z', '$x', '$y'));

  /// The cached tile, or null.
  Future<Uint8List?> get(LakeWater water, int z, int x, int y) async {
    final file = _file(water, z, x, y);
    final pending = _pending[file.path];
    if (pending != null) return pending;
    if (_hidden.containsKey(file.path)) return null;
    try {
      final bytes = await file.readAsBytes();
      // Mark as recently used; failures only cost eviction accuracy.
      file.setLastModified(DateTime.now()).ignore();
      return bytes;
    } on FileSystemException {
      return null;
    }
  }

  /// Stores a tile and evicts the oldest ones beyond the budget. [get]
  /// returns the tile from the moment this is called; the future completes
  /// once it is on disk.
  Future<void> put(LakeWater water, int z, int x, int y, Uint8List bytes) {
    final file = _file(water, z, x, y);
    _pending[file.path] = bytes;
    // The removal this write replaces; one asked for later still counts.
    final replaced = _hidden[file.path];
    // Writes and evictions run one at a time, so the running total stays
    // right without locking the reads.
    return _serial(() async {
      final tmp = File('${file.path}.tmp');
      try {
        // The total before this write (a first call scans the disk, which
        // must not see the new file yet).
        final base = await _size();
        await file.parent.create(recursive: true);
        final before = await file.exists() ? await file.length() : 0;
        await tmp.writeAsBytes(bytes, flush: true);
        await tmp.rename(file.path);
        _unhide(file.path, replaced);
        _total = base - before + bytes.length;
        if (_total! > budgetBytes) await _evict();
      } on FileSystemException catch (e) {
        _log.warning('Could not cache a lake tile', error: e);
        try {
          if (await tmp.exists()) await tmp.delete();
        } on FileSystemException {
          // Eviction removes it later.
        }
      } finally {
        if (identical(_pending[file.path], bytes)) _pending.remove(file.path);
      }
    });
  }

  /// Removes one cached tile, such as one that would not decode, so the
  /// next read fetches it again. [get] no longer returns it from the moment
  /// this is called, a write of it still queued included; a tile [put]
  /// afterwards is returned as usual.
  Future<void> remove(LakeWater water, int z, int x, int y) {
    final file = _file(water, z, x, y);
    final removal = Object();
    _pending.remove(file.path);
    _hidden[file.path] = removal;
    return _serial(() async {
      try {
        if (await file.exists()) {
          final length = await file.length();
          await file.delete();
          final total = _total;
          if (total != null) _total = total - length;
        }
        _unhide(file.path, removal);
      } on FileSystemException catch (e) {
        // Count again on the next write; eviction removes it later.
        _total = null;
        _log.warning('Could not remove a lake tile', error: e);
      }
    });
  }

  /// Shows [path] again, unless a removal newer than [removal] hides it.
  void _unhide(String path, Object? removal) {
    if (identical(_hidden[path], removal)) _hidden.remove(path);
  }

  /// Removes every cached tile. Throws [FileSystemException] when a tile
  /// cannot be removed (in use on Windows); the cache keeps working, with
  /// what is left counted again on the next size query.
  Future<void> clear() => _serial(() async {
    try {
      if (await root.exists()) await root.delete(recursive: true);
      _total = 0;
    } on FileSystemException {
      // Part of it may be gone: count again on the next write.
      _total = null;
      rethrow;
    }
  });

  /// Bytes on disk now.
  Future<int> sizeBytes() => _serial(_size);

  /// Runs [task] after every earlier write, clear and size query. The queue
  /// goes on after a failure: the error is the caller's, and a later task
  /// must not inherit it.
  Future<T> _serial<T>(Future<T> Function() task) {
    final result = _work.then((_) => task());
    _work = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<int> _size() async {
    if (_total != null) return _total!;
    var total = 0;
    await for (final f in _files()) {
      total += await f.length();
    }
    return _total = total;
  }

  /// Every cached tile, and leftover temporary files of interrupted writes
  /// (they count against the budget, so eviction reclaims them).
  Stream<File> _files() async* {
    if (!await root.exists()) return;
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (e is File) yield e;
    }
  }

  /// Down to 90 % of the budget, oldest first.
  Future<void> _evict() async {
    final files = <(File, DateTime, int)>[];
    await for (final f in _files()) {
      final stat = await f.stat();
      files.add((f, stat.modified, stat.size));
    }
    files.sort((a, b) => a.$2.compareTo(b.$2));
    var total = files.fold<int>(0, (sum, f) => sum + f.$3);
    final target = budgetBytes * 0.9;
    for (final (file, _, size) in files) {
      if (total <= target) break;
      try {
        await file.delete();
        total -= size;
      } on FileSystemException {
        // In use or gone: skip it.
      }
    }
    _total = total;
  }
}
