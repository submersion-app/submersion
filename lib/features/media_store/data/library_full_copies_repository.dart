import 'package:drift/drift.dart';
import 'package:equatable/equatable.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/services/sync/sync_fact_groups.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/library_thumbnail_sql.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/domain/media_backup_status.dart';

/// A photo library item whose full copy is in the media store although only
/// its thumbnail should be (issue #5815).
class LibraryFullCopy extends Equatable {
  const LibraryFullCopy({
    required this.mediaId,
    required this.contentHash,
    required this.bytes,
  });

  final String mediaId;
  final String contentHash;

  /// What removing it frees, as far as the row knows: 0 when it does not.
  final int bytes;

  @override
  List<Object?> get props => [mediaId, contentHash, bytes];
}

/// Finds the full copies this device may try to remove, and forgets one
/// once it is gone (issue #5815).
class LibraryFullCopiesRepository {
  LibraryFullCopiesRepository({
    AppDatabase? database,
    SyncRepository? syncRepository,
  }) : _database = database,
       _syncRepository = syncRepository ?? SyncRepository();

  final AppDatabase? _database;
  final SyncRepository _syncRepository;

  AppDatabase get _db => _database ?? DatabaseService.instance.database;

  /// The covered rows with a full copy in store [storeId], or in one they do
  /// not name, whose photo this device could have in its own library: the
  /// ones it linked, and on an Apple device the ones another Apple device
  /// linked and Apple identified.
  ///
  /// Whether the photo really is here is the removal's question, asked one
  /// row at a time just before the delete.
  Future<List<LibraryFullCopy>> find({
    required String storeId,
    required LibraryThumbnailRule rule,
  }) async {
    final device = rule.deviceId;
    if (!rule.ownIsOn || device == null) return const [];
    final m = _db.media;
    final mine = m.originDeviceId.equals(device);
    final query = _db.selectOnly(m)
      ..addColumns([
        m.id,
        m.contentHash,
        m.remoteUploadedAt,
        m.contentSizeBytes,
        m.remoteCompressedUploadedAt,
        m.compressedSizeBytes,
      ])
      ..where(
        m.contentHash.isNotNull() &
            (m.remoteUploadedAt.isNotNull() |
                m.remoteCompressedUploadedAt.isNotNull()) &
            (m.remoteStoreId.isNull() | m.remoteStoreId.equals(storeId)) &
            coveredByLibraryRule(m, rule) &
            (rule.library == PhotoLibraryKind.apple
                ? mine |
                      (m.cloudAssetId.isNotNull() &
                          m.cloudAssetId.equals('').not())
                : mine),
      )
      ..orderBy([OrderingTerm.asc(m.id)]);
    return [
      for (final row in await query.get())
        LibraryFullCopy(
          mediaId: row.read(m.id)!,
          contentHash: row.read(m.contentHash)!,
          bytes:
              (row.read(m.remoteUploadedAt) == null
                  ? 0
                  : row.read(m.contentSizeBytes) ?? 0) +
              (row.read(m.remoteCompressedUploadedAt) == null
                  ? 0
                  : row.read(m.compressedSizeBytes) ?? 0),
        ),
    ];
  }

  /// Every item with the bytes [contentHash] names: they share one object in
  /// the store, so it may go only when none of them needs it.
  Future<List<MediaItem>> rowsWithHash(String contentHash) async {
    final rows = await (_db.select(
      _db.media,
    )..where((m) => m.contentHash.equals(contentHash))).get();
    return [for (final row in rows) mediaItemFromRow(row)];
  }

  /// The item a removal of the bytes [contentHash] names should run for,
  /// when store [storeId] holds a full copy that no row has on record: the
  /// last item that needed it was deleted, or its record was lost.
  ///
  /// Null when some row does need it, still waits for its first upload, or
  /// this device could not look for the photo in its library.
  Future<String?> leftoverOwner(
    String contentHash, {
    required String storeId,
    required LibraryThumbnailRule rule,
  }) async {
    if (!rule.ownIsOn) return null;
    final rows = [
      for (final row in await rowsWithHash(contentHash))
        stampsInStore(row, storeId),
    ];
    final settled = rows.every(
      (row) =>
          rule.covers(row) &&
          !hasFullCopyStamp(row) &&
          row.remoteThumbUploadedAt != null,
    );
    if (!settled) return null;
    for (final row in rows) {
      if (rule.isOwn(row.originDeviceId) ||
          rule.library == PhotoLibraryKind.apple &&
              (row.cloudAssetId?.isNotEmpty ?? false)) {
        return row.id;
      }
    }
    return null;
  }

  /// Records that one full copy of [seen] is no longer its own: the
  /// [original], or else the compressed one. Its thumbnail stamp stays, so it
  /// still counts as copied.
  ///
  /// Only while the row still has on record what [seen] has: the same bytes,
  /// store and stamp. The copy went in a call to the store, and a sync in the
  /// meantime may have brought the record of another one, which is still
  /// there. Returns whether it was recorded.
  Future<bool> clearCopyStamp(MediaItem seen, {required bool original}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // One transaction, for the reason MediaRepository.clearRemoteUploaded
    // gives: a fact and the clock that orders it must not come apart.
    final cleared = await _db.transaction(() async {
      final rows =
          await (_db.update(
            _db.media,
          )..where((m) => _sameCopy(m, seen, original: original))).write(
            original
                ? MediaCompanion(
                    remoteUploadedAt: const Value(null),
                    updatedAt: Value(now),
                  )
                : MediaCompanion(
                    remoteCompressedUploadedAt: const Value(null),
                    compressedLevel: const Value(null),
                    compressedSizeBytes: const Value(null),
                    updatedAt: Value(now),
                  ),
          );
      if (rows == 0) return false;
      await _syncRepository.markFactsPending(
        entityType: 'media',
        recordId: seen.id,
        localUpdatedAt: now,
        group: SyncFactGroups.mediaUpload,
      );
      return true;
    });
    if (cleared) SyncEventBus.notifyLocalChange();
    return cleared;
  }

  /// Whether the row still has the copy on record that [seen] has. Never for
  /// one [seen] does not have.
  static Expression<bool> _sameCopy(
    $MediaTable m,
    MediaItem seen, {
    required bool original,
  }) {
    final stamp = original
        ? seen.remoteUploadedAt
        : seen.remoteCompressedUploadedAt;
    final hash = seen.contentHash;
    if (stamp == null || hash == null) return const Constant(false);
    return m.id.equals(seen.id) &
        m.contentHash.equals(hash) &
        m.remoteStoreId.equalsNullable(seen.remoteStoreId) &
        (original ? m.remoteUploadedAt : m.remoteCompressedUploadedAt).equals(
          stamp.millisecondsSinceEpoch,
        );
  }

  /// Runs [write] if [mediaId] still has the bytes [contentHash] names, as
  /// one step with the question. Returns false when it does not, or what
  /// [write] answered.
  Future<bool> ifBytesAre(
    String mediaId,
    String contentHash,
    Future<bool> Function() write,
  ) => SyncEventBus.holdNotices(
    () => _db.transaction(() async {
      final row =
          await (_db.select(_db.media)..where(
                (m) => m.id.equals(mediaId) & m.contentHash.equals(contentHash),
              ))
              .getSingleOrNull();
      return row != null && await write();
    }),
  );
}
