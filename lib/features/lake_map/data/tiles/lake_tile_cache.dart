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
/// its old tiles unread until they are evicted. When the files exceed
/// [budgetBytes], the least recently used ones go first (read time is kept
/// as the file's modification time).
class LakeTileCache {
  LakeTileCache(this.root, {this.budgetBytes = 256 * 1024 * 1024});

  final Directory root;
  final int budgetBytes;

  int? _total;
  Future<void> _work = Future.value();

  File _file(LakeWater water, int z, int x, int y) => File(
    p.join(
      root.path,
      water.id,
      water.asset.sha256.substring(0, 12),
      '$z',
      '$x',
      '$y',
    ),
  );

  /// The cached tile, or null.
  Future<Uint8List?> get(LakeWater water, int z, int x, int y) async {
    final file = _file(water, z, x, y);
    try {
      final bytes = await file.readAsBytes();
      // Mark as recently used; failures only cost eviction accuracy.
      file.setLastModified(DateTime.now()).ignore();
      return bytes;
    } on FileSystemException {
      return null;
    }
  }

  /// Stores a tile and evicts the oldest ones beyond the budget.
  Future<void> put(LakeWater water, int z, int x, int y, Uint8List bytes) {
    // Writes and evictions run one at a time, so the running total stays
    // right without locking the reads.
    return _enqueue(() async {
      final file = _file(water, z, x, y);
      final tmp = File('${file.path}.tmp');
      try {
        // The total before this write (a first call scans the disk, which
        // must not see the new file yet).
        final base = await _size();
        await file.parent.create(recursive: true);
        final before = await file.exists() ? await file.length() : 0;
        await tmp.writeAsBytes(bytes, flush: true);
        await tmp.rename(file.path);
        _total = base - before + bytes.length;
        if (_total! > budgetBytes) await _evict();
      } on FileSystemException catch (e) {
        _log.warning('Could not cache a lake tile', error: e);
        try {
          if (await tmp.exists()) await tmp.delete();
        } on FileSystemException {
          // Eviction removes it later.
        }
      }
    });
  }

  /// Removes every cached tile. Throws [FileSystemException] when a file
  /// cannot be removed (in use); the cache stays usable then.
  Future<void> clear() {
    return _enqueue(() async {
      try {
        if (await root.exists()) await root.delete(recursive: true);
        _total = 0;
      } on FileSystemException {
        // Part of it may be gone: count the disk again on the next write.
        _total = null;
        rethrow;
      }
    });
  }

  /// Runs [step] after every earlier write or clear. Its failure reaches
  /// its own caller only: kept in [_work], it would fail every later step
  /// unrun.
  Future<void> _enqueue(Future<void> Function() step) {
    final done = _work.then((_) => step());
    _work = done.then<void>((_) {}, onError: (Object _) {});
    return done;
  }

  /// Bytes on disk now.
  Future<int> sizeBytes() => _work.then((_) => _size());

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
