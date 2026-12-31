import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/services/sync/sync_fact_groups.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

/// The sources a photo can be moved to a connector from (issue #6293): what
/// the diver attached themselves. A photo of a subscribed album belongs to
/// that album, and its next poll would add it again.
const Set<MediaSourceType> kRelinkableSources = {
  MediaSourceType.platformGallery,
  MediaSourceType.localFile,
  MediaSourceType.mediaStore,
};

/// Whether the media store holds [item]'s original or compressed copy but no
/// thumbnail. Such a photo is not moved to a connector: the thumbnail backed
/// up for it there gives the row a new content hash, and the store's clean-up
/// would then delete the copy that no row names any more.
bool storedWithoutThumb(domain.MediaItem item) =>
    item.remoteThumbUploadedAt == null &&
    (item.remoteUploadedAt != null || item.remoteCompressedUploadedAt != null);

/// One row to move onto a connector's asset. [item] is the row as it was
/// when the diver was asked.
typedef ConnectorLinkWrite = ({
  domain.MediaItem item,
  String accountId,
  String remoteAssetId,

  /// The asset's file name, for a row that kept none.
  String? fileName,
});

/// The media a connector's scan finds already attached, and their move onto
/// the connector (issue #6293). Apart from `media_repository.dart`, which is
/// past the file size limit.
class ConnectorLinkRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final _sync = SyncRepository();

  /// The photos and videos on each of [diveIds], by dive: those with a
  /// relinkable source, and those a connector holds. One on several of the
  /// dives is listed under each. A signature and a gear check-in photo are
  /// no pictures of a dive.
  Future<Map<String, List<domain.MediaItem>>> attachedByDive(
    Set<String> diveIds,
  ) async {
    final byId = <String, domain.MediaItem>{};
    for (final chunk in seriesIdChunks(diveIds.toList())) {
      final rows =
          await (_db.select(_db.media)..where(
                (m) =>
                    MediaOwnerLinkRepository.ownedByAny(
                      _db,
                      MediaOwnerKind.dive,
                      chunk,
                    ) &
                    m.fileType.isIn(const ['photo', 'video']) &
                    m.observationId.isNull() &
                    m.sourceType.isIn([
                      for (final source in kRelinkableSources) source.name,
                      MediaSourceType.serviceConnector.name,
                    ]),
              ))
              .get();
      for (final row in rows) {
        byId[row.id] = mediaItemFromRow(row, null);
      }
    }
    final byDive = <String, List<domain.MediaItem>>{};
    for (final item in await withOwners(_db, byId.values.toList())) {
      for (final diveId in item.owners.idsOf(MediaOwnerKind.dive)) {
        if (diveIds.contains(diveId)) (byDive[diveId] ??= []).add(item);
      }
    }
    return byDive;
  }

  /// The ids of the accounts in the library. Removing one leaves the rows
  /// of its photos.
  Future<Set<String>> accountIds() async {
    final id = _db.connectedAccounts.id;
    final rows = await (_db.selectOnly(
      _db.connectedAccounts,
    )..addColumns([id])).get();
    return {for (final row in rows) row.read(id)!};
  }

  /// Moves each row of [writes] onto its connector asset, all or none.
  /// Only where the row's bytes come from changes, so its species, people,
  /// caption, tags and place on the profile stay with it.
  ///
  /// A row without a file name gets the asset's, where the media store cannot
  /// have its original ([_nameNameless]): nothing else tells a gallery scan
  /// later that the photo it found is this one.
  ///
  /// A row that no longer points where it did when the diver was asked
  /// (relinked meanwhile, or gone) is left alone, and so are one whose asset
  /// another row links by now and one uploaded without its thumbnail
  /// ([storedWithoutThumb]). Returns the ids of the rows moved.
  ///
  /// The iCloud id stays: only a gallery row is resolved by it, and it lets
  /// an import of the same photo find this row. The upload stamps stay too,
  /// as the copy still serves devices without the connector.
  Future<Set<String>> relink(List<ConnectorLinkWrite> writes) async {
    if (writes.isEmpty) return const {};
    final now = DateTime.now().millisecondsSinceEpoch;
    // As when a connector row is created: this device uploads its copy.
    final origin = await _sync.getDeviceId();
    final moved = await _db.transaction(() async {
      final moved = <String>{};
      // Read once: no index finds a row by its asset.
      final linked = await _linkedAssetIds();
      final hasStore = await _hasMediaStore();
      for (final write in writes) {
        if (linked.contains(write.remoteAssetId)) continue;
        final item = write.item;
        final written =
            await (_db.update(_db.media)..where(
                  (m) =>
                      m.id.equals(item.id) &
                      m.sourceType.equals(item.sourceType.name) &
                      m.platformAssetId.equalsNullable(item.platformAssetId) &
                      m.localPath.equalsNullable(item.localPath) &
                      m.connectorAccountId.equalsNullable(
                        item.connectorAccountId,
                      ) &
                      m.remoteAssetId.equalsNullable(item.remoteAssetId) &
                      // As [storedWithoutThumb], on the row as it is now.
                      (m.remoteThumbUploadedAt.isNotNull() |
                          (m.remoteUploadedAt.isNull() &
                              m.remoteCompressedUploadedAt.isNull())),
                ))
                .write(
                  MediaCompanion(
                    sourceType: Value(MediaSourceType.serviceConnector.name),
                    connectorAccountId: Value(write.accountId),
                    remoteAssetId: Value(write.remoteAssetId),
                    platformAssetId: const Value(null),
                    localPath: const Value(null),
                    bookmarkRef: const Value(null),
                    filePath: const Value(''),
                    originDeviceId: Value(origin),
                    isOrphaned: const Value(false),
                    lastVerifiedAt: Value(now),
                    updatedAt: Value(now),
                  ),
                );
        if (written == 0) continue;
        await _nameNameless(item.id, write.fileName, hasStore: hasStore);
        await _sync.markRecordPending(
          entityType: 'media',
          recordId: item.id,
          localUpdatedAt: now,
          alsoStamp: const [SyncFactGroups.mediaVerification],
        );
        moved.add(item.id);
        linked.add(write.remoteAssetId);
      }
      return moved;
    });
    if (moved.isNotEmpty) SyncEventBus.notifyLocalChange();
    return moved;
  }

  /// Gives the row [id] the name [fileName] when it has none. Not when the
  /// media store may have its original: that is found by the extension of the
  /// row's name (`StoreKeys.objectKey`), so a name would lose it.
  ///
  /// In a library that has a store ([hasStore]), a row without the stamp of
  /// an original tells nothing: the upload may be running, or be another
  /// device's whose stamp has not synced yet. Only the stamp of a compressed
  /// copy, found without the name, says that no original goes there.
  Future<void> _nameNameless(
    String id,
    String? fileName, {
    required bool hasStore,
  }) async {
    if (fileName == null || fileName.trim().isEmpty) return;
    await (_db.update(_db.media)..where((m) {
          final nameless =
              m.id.equals(id) &
              (m.originalFilename.isNull() |
                  m.originalFilename.trim().equals('')) &
              m.remoteUploadedAt.isNull();
          return hasStore
              ? nameless & m.remoteCompressedUploadedAt.isNotNull()
              : nameless;
        }))
        .write(MediaCompanion(originalFilename: Value(fileName)));
  }

  /// Whether the library keeps its photos in a media store, attached on this
  /// device or not: the roster of stores syncs.
  Future<bool> _hasMediaStore() async {
    final id = _db.mediaStores.id;
    final rows =
        await (_db.selectOnly(_db.mediaStores)
              ..addColumns([id])
              ..limit(1))
            .get();
    return rows.isNotEmpty;
  }

  /// The assets connector rows link, under any account: a shared asset is
  /// one photo in all of them, as it is to a scan
  /// (`MediaRepository.getConnectorRemoteAssetIds`).
  Future<Set<String>> _linkedAssetIds() async {
    final m = _db.media;
    final rows =
        await (_db.selectOnly(m)
              ..addColumns([m.remoteAssetId])
              ..where(
                m.sourceType.equals(MediaSourceType.serviceConnector.name) &
                    m.remoteAssetId.isNotNull(),
              ))
            .get();
    return {for (final row in rows) row.read(m.remoteAssetId)!};
  }
}
