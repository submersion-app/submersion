import 'dart:io';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

/// Index kind of a kept full copy (an original or a rendition).
const String keptKind = 'kept';

/// Index kind of a kept thumbnail or video poster.
const String keptThumbKind = 'keptThumb';

const _keptDir = 'kept';
const _keptThumbsDir = 'kept_thumbs';
const _partialDir = '.partial';

/// Offline copies of the media store's files that the diver asked this device
/// to keep (issue #5443).
///
/// Content-addressed like [MediaCacheStore] and indexed in the same
/// `media_cache_entries` table under kinds of its own, which the media cache
/// never reads, evicts or clears. The difference is the root: application
/// support rather than the OS cache directory, so the OS never empties it, and
/// no cap, so nothing here is evicted. Only the keeper removes a copy, when
/// it is no longer wanted.
///
/// These are copies of what the store holds, never the diver's originals:
/// removing one loses nothing that cannot be downloaded again.
class KeptCopyStore {
  KeptCopyStore({required LocalCacheDatabase database, required Directory root})
    : _db = database,
      _root = root;

  final LocalCacheDatabase _db;
  final Directory _root;

  /// Whether [database] indexes any kept copy, without touching the disk or
  /// needing the root: readers ask this before opening the pool, so a device
  /// that keeps nothing pays one indexed read and no path lookup.
  static Future<bool> anyKept(LocalCacheDatabase database) async {
    final entries = database.mediaCacheEntries;
    final query = database.selectOnly(entries)
      ..addColumns([entries.contentHash])
      ..where(entries.kind.isIn(const [keptKind, keptThumbKind]))
      ..limit(1);
    return (await query.get()).isNotEmpty;
  }

  /// Where kept copies live.
  Directory get root => _root;

  /// Extension every kept thumbnail is stored under.
  static const String thumbExtension = 'jpg';

  String _kind(bool thumb) => thumb ? keptThumbKind : keptKind;

  String _relativePath(String hash, {required bool thumb, String? extension}) {
    final ext = thumb ? thumbExtension : extension;
    return p.join(
      thumb ? _keptThumbsDir : _keptDir,
      hash.length >= 2 ? hash.substring(0, 2) : '__',
      ext == null || ext.isEmpty ? hash : '$hash.$ext',
    );
  }

  Future<MediaCacheEntry?> _row(String hash, {required bool thumb}) =>
      (_db.select(_db.mediaCacheEntries)..where(
            (t) => t.contentHash.equals(hash) & t.kind.equals(_kind(thumb)),
          ))
          .getSingleOrNull();

  Future<void> _deleteRow(String hash, {required bool thumb}) =>
      (_db.delete(_db.mediaCacheEntries)..where(
            (t) => t.contentHash.equals(hash) & t.kind.equals(_kind(thumb)),
          ))
          .go();

  /// The kept copy of [contentHash] and the store version its bytes are of
  /// (null for an original, a rendition's stamp otherwise), or null when
  /// there is none. A row whose file has gone is dropped and reads as
  /// missing.
  Future<({File file, int? sourceVersion})?> entry(
    String contentHash, {
    required bool thumb,
  }) async {
    final row = await _row(contentHash, thumb: thumb);
    if (row == null) return null;
    final file = File(p.join(_root.path, row.relativePath));
    try {
      if (await file.exists()) {
        return (file: file, sourceVersion: row.sourceVersion);
      }
    } on FileSystemException {
      return null;
    }
    await _deleteRow(contentHash, thumb: thumb);
    return null;
  }

  /// The kept copy of [contentHash], or null when there is none.
  ///
  /// A copy whose `sourceVersion` is older than [freshAfter] (a rendition
  /// the store has since replaced) reads as missing but is left for the
  /// keeper to replace, so it goes on taking its place on disk until the new
  /// one arrives.
  Future<File?> find(
    String contentHash, {
    required bool thumb,
    DateTime? freshAfter,
  }) async {
    final kept = await entry(contentHash, thumb: thumb);
    if (kept == null) return null;
    final version = kept.sourceVersion;
    if (freshAfter != null &&
        (version == null || version < freshAfter.millisecondsSinceEpoch)) {
      return null;
    }
    return kept.file;
  }

  /// Moves [source] into the pool under [contentHash] and indexes it. A copy
  /// already kept under another name is replaced.
  Future<File> put(
    String contentHash,
    File source, {
    required bool thumb,
    String? extension,
    int? sourceVersion,
  }) async {
    final relative = _relativePath(
      contentHash,
      thumb: thumb,
      extension: extension,
    );
    final superseded = (await _row(contentHash, thumb: thumb))?.relativePath;
    final dest = File(p.join(_root.path, relative));
    await dest.parent.create(recursive: true);
    try {
      await source.rename(dest.path);
    } on FileSystemException {
      // Across volumes a rename fails; copy, then drop the source.
      await source.copy(dest.path);
      await source.delete();
    }
    final now = clock.now().millisecondsSinceEpoch;
    await _db
        .into(_db.mediaCacheEntries)
        .insertOnConflictUpdate(
          MediaCacheEntriesCompanion.insert(
            contentHash: contentHash,
            kind: _kind(thumb),
            relativePath: relative,
            sizeBytes: await dest.length(),
            lastAccessedAt: now,
            createdAt: now,
            sourceVersion: Value(sourceVersion),
          ),
        );
    if (superseded != null && superseded != relative) {
      await _bestEffortDelete(File(p.join(_root.path, superseded)));
    }
    return dest;
  }

  /// Where the download of [contentHash] collects, on the pool's volume so
  /// [put] is a rename. Survives a restart, so the next attempt resumes.
  Future<File> partialFile(String contentHash) async {
    final dir = Directory(p.join(_root.path, _partialDir));
    await dir.create(recursive: true);
    return File(p.join(dir.path, contentHash));
  }

  Future<void> discardPartial(String contentHash) =>
      _bestEffortDelete(File(p.join(_root.path, _partialDir, contentHash)));

  /// Hashes with a partial download waiting.
  Future<Set<String>> partialHashes() async {
    final dir = Directory(p.join(_root.path, _partialDir));
    try {
      if (!await dir.exists()) return {};
      return {
        await for (final entry in dir.list())
          if (entry is File) p.basename(entry.path),
      };
    } on FileSystemException {
      return {};
    }
  }

  /// Removes both kinds kept for [contentHash], files and rows.
  Future<void> remove(String contentHash) async {
    for (final thumb in [false, true]) {
      final row = await _row(contentHash, thumb: thumb);
      if (row == null) continue;
      await _bestEffortDelete(File(p.join(_root.path, row.relativePath)));
      await _deleteRow(contentHash, thumb: thumb);
    }
  }

  /// Hashes with a kept full copy.
  Future<Set<String>> keptHashes() async => (await keptVersions()).keys.toSet();

  /// Each kept full copy's hash and the store version its bytes are of.
  Future<Map<String, int?>> keptVersions() async {
    final entries = _db.mediaCacheEntries;
    final query = _db.selectOnly(entries)
      ..addColumns([entries.contentHash, entries.sourceVersion])
      ..where(entries.kind.equals(keptKind));
    return {
      for (final row in await query.get())
        row.read(entries.contentHash)!: row.read(entries.sourceVersion),
    };
  }

  /// Hashes with a kept thumbnail.
  Future<Set<String>> keptThumbHashes() async =>
      (await keptThumbVersions()).keys.toSet();

  /// Each kept thumbnail's hash and the upload stamp its bytes are of.
  Future<Map<String, int?>> keptThumbVersions() async {
    final entries = _db.mediaCacheEntries;
    final query = _db.selectOnly(entries)
      ..addColumns([entries.contentHash, entries.sourceVersion])
      ..where(entries.kind.equals(keptThumbKind));
    return {
      for (final row in await query.get())
        row.read(entries.contentHash)!: row.read(entries.sourceVersion),
    };
  }

  /// Bytes kept per hash, full copy and thumbnail together.
  Future<Map<String, int>> sizes() async {
    final entries = _db.mediaCacheEntries;
    final bytes = entries.sizeBytes.sum();
    final query = _db.selectOnly(entries)
      ..addColumns([entries.contentHash, bytes])
      ..where(entries.kind.isIn(const [keptKind, keptThumbKind]))
      ..groupBy([entries.contentHash]);
    return {
      for (final row in await query.get())
        row.read(entries.contentHash)!: row.read(bytes) ?? 0,
    };
  }

  /// Bytes of each kept thumbnail, by hash.
  Future<Map<String, int>> thumbSizes() async {
    final entries = _db.mediaCacheEntries;
    final query = _db.selectOnly(entries)
      ..addColumns([entries.contentHash, entries.sizeBytes])
      ..where(entries.kind.equals(keptThumbKind));
    return {
      for (final row in await query.get())
        row.read(entries.contentHash)!: row.read(entries.sizeBytes) ?? 0,
    };
  }

  /// Bytes kept in all.
  Future<int> totalBytes() => bytesIn(_db);

  /// Bytes kept in all according to [database]'s index: the Storage page's
  /// measure, which needs no root.
  static Future<int> bytesIn(LocalCacheDatabase database) async {
    final entries = database.mediaCacheEntries;
    final bytes = entries.sizeBytes.sum();
    final query = database.selectOnly(entries)
      ..addColumns([bytes])
      ..where(entries.kind.isIn(const [keptKind, keptThumbKind]));
    return (await query.getSingle()).read(bytes) ?? 0;
  }

  /// Removes every row whose file has gone, and returns how many. One stat
  /// per row, so the keeper runs it at most once a day.
  Future<int> dropMissing() async {
    final rows = await (_db.select(
      _db.mediaCacheEntries,
    )..where((t) => t.kind.isIn(const [keptKind, keptThumbKind]))).get();
    var dropped = 0;
    for (final row in rows) {
      if (await File(p.join(_root.path, row.relativePath)).exists()) continue;
      await _deleteRow(row.contentHash, thumb: row.kind == keptThumbKind);
      dropped++;
    }
    return dropped;
  }

  /// Removes every kept copy, row and partial. The root itself stays, so it
  /// keeps its exclusion from device backups.
  Future<void> clearAll() async {
    await (_db.delete(
      _db.mediaCacheEntries,
    )..where((t) => t.kind.isIn(const [keptKind, keptThumbKind]))).go();
    try {
      if (!await _root.exists()) return;
      await for (final entry in _root.list()) {
        try {
          await entry.delete(recursive: true);
        } on FileSystemException {
          // A file held open elsewhere survives; nothing indexes it now.
        }
      }
    } on FileSystemException {
      return;
    }
  }

  /// Moves [contentHash]'s entry in the media cache into the pool, sparing a
  /// download. True when it did.
  ///
  /// [rendition] picks the cache pool; a rendition older than [sourceVersion]
  /// is not taken, since the store holds a newer one.
  Future<bool> promoteFrom(
    MediaCacheStore cache,
    String contentHash, {
    required bool rendition,
    int? sourceVersion,
    String? extension,
  }) async {
    final kind = rendition ? MediaCacheKind.rendition : MediaCacheKind.original;
    final File? cached;
    try {
      cached = await cache.get(
        contentHash,
        kind,
        freshAfter: rendition && sourceVersion != null
            ? DateTime.fromMillisecondsSinceEpoch(sourceVersion)
            : null,
      );
    } on FileSystemException {
      return false;
    }
    if (cached == null) return false;
    await put(
      contentHash,
      cached,
      thumb: false,
      extension: extension,
      sourceVersion: sourceVersion,
    );
    await cache.remove(contentHash, kind);
    return true;
  }

  Future<void> _bestEffortDelete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // One stale file left behind; the daily sweep or the next put retries.
    }
  }
}
