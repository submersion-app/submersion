import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/sync/sync_fact_groups.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/media_store/media_key_reference.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/media_awaiting_owner.dart';
import 'package:submersion/features/media/data/repositories/media_gear_repository.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/repair/media_repair_service.dart';
import 'package:submersion/features/media/data/services/species_tag_removal.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/photo_gps_point_selector.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/media_store/data/library_thumbnail_sql.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart'
    show TagScope;

class MediaRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _tagLinks = TagLinkRepository(TagScope.media);
  final _people = MediaPeopleRepository();
  final _gear = MediaGearRepository();
  final _owners = MediaOwnerLinkRepository();
  // Species tags go through the untag rule before their photo is deleted,
  // so the sighting a tag logged goes too (issue #5845).
  final _speciesTags = SpeciesTagRemoval(
    tags: MediaSpeciesRepository(),
    species: SpeciesRepository(),
  );
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(MediaRepository);

  /// Trailing-debounce window applied to [watchMediaChanges].
  ///
  /// A sync applies remote changes as many per-changeset transactions, and a
  /// bulk photo import inserts one row per file; un-coalesced, every commit
  /// would re-invalidate every listening provider. Debouncing collapses a
  /// write burst into a single tick that fires once writes go quiet.
  static const changeTickDebounce = Duration(milliseconds: 300);

  /// Emits whenever the `media` table changes so cross-feature providers can
  /// refresh after a delete, an import, or a sync -- including writes that go
  /// straight to the database and so bypass the notifier paths that invalidate
  /// per-dive media providers.
  ///
  /// Covers `media_enrichment` as well as `media`.
  ///
  /// This tick was scoped to `media` alone on the reasoning that consumers
  /// render the media rows themselves and not the joined enrichment values.
  /// That is not true of the fullscreen viewer, and the reads behind the tick
  /// left-outer-join the enrichment table regardless, so a row written there
  /// changes what they return just as much as a write to `media` does.
  ///
  /// The narrower scope made the enrichment backfill invisible: it computed
  /// and saved the depth and elapsed values, no provider re-read them, and
  /// the depth chips, mini profile and dive computer stayed absent until the
  /// viewer was closed and reopened. Newly linked media hit that every time,
  /// since linking is precisely when the enrichment does not exist yet.
  ///
  /// It covers `trips`, `trip_shares` and `trip_hides` too: a photo on a trip
  /// itself shows only where its trip does (issue #1746), so sharing or
  /// hiding a trip changes what the site, trip, buddy and species reads
  /// return with no media row written.
  Stream<void> watchMediaChanges() => _db
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          _db.media,
          _db.mediaEnrichment,
          _db.mediaSpecies,
          _db.mediaOwnerLinks,
          _db.trips,
          _db.tripShares,
          _db.tripHides,
        ]),
      )
      .debounce(changeTickDebounce);

  /// `media` linked to [ownerId] of [kind] (issue #5272).
  Expression<bool> _ownedBy(MediaOwnerKind kind, String ownerId) =>
      MediaOwnerLinkRepository.ownedBy(_db, kind, ownerId);

  /// Get all media for a dive, ordered by takenAt
  /// Includes enrichment data (depth, temperature) if available
  Future<List<domain.MediaItem>> getMediaForDive(String diveId) async {
    try {
      // Use LEFT JOIN to fetch media with optional enrichment data in one query
      final query =
          _db.select(_db.media).join([
              leftOuterJoin(
                _db.mediaEnrichment,
                enrichmentJoinOn(_db, diveId: diveId),
              ),
            ])
            ..where(_ownedBy(MediaOwnerKind.dive, diveId))
            ..orderBy([OrderingTerm.asc(_db.media.takenAt)]);

      final rows = await query.get();
      return await withOwners(_db, [
        for (final row in rows)
          mediaItemFromRow(
            row.readTable(_db.media),
            row.readTableOrNull(_db.mediaEnrichment),
          ),
      ]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get media for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get all media directly attached to a site, ordered by takenAt.
  /// Enrichment rides along for rows that are also dive-linked.
  Future<List<domain.MediaItem>> getMediaForSite(String siteId) =>
      getMediaForSiteVisibleTo(siteId, diverId: null);

  /// [getMediaForSite] as [diverId] sees it: a photo also on a trip itself
  /// shows only where its trip does (issue #1746). Every row for null.
  Future<List<domain.MediaItem>> getMediaForSiteVisibleTo(
    String siteId, {
    required String? diverId,
  }) async {
    try {
      final query =
          _db.select(_db.media).join([
              leftOuterJoin(_db.mediaEnrichment, enrichmentJoinOn(_db)),
            ])
            ..where(
              _ownedBy(MediaOwnerKind.site, siteId) &
                  VisibilityFilter.tripMediaVisibleTo(_db, _db.media, diverId),
            )
            ..orderBy([OrderingTerm.asc(_db.media.takenAt)]);

      final rows = await query.get();
      return await withOwners(_db, [
        for (final row in rows)
          mediaItemFromRow(
            row.readTable(_db.media),
            row.readTableOrNull(_db.mediaEnrichment),
          ),
      ]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get media for site: $siteId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// How many photos and videos the library holds, whatever they are
  /// attached to: what a photo store would keep copies of. Signatures and
  /// documents are not counted.
  Future<int> countPhotosAndVideos() async {
    final count = _db.media.id.count();
    final query = _db.selectOnly(_db.media)
      ..addColumns([count])
      ..where(_db.media.fileType.isIn(const ['photo', 'video']));
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  /// Count of media directly attached to a site (badges/headers).
  Future<int> getMediaCountForSite(String siteId) =>
      getMediaCountForSiteVisibleTo(siteId, diverId: null);

  /// [getMediaCountForSite] as [diverId] sees it, as
  /// [getMediaForSiteVisibleTo] reads.
  Future<int> getMediaCountForSiteVisibleTo(
    String siteId, {
    required String? diverId,
  }) async {
    final count = _db.media.id.count();
    final query = _db.selectOnly(_db.media)
      ..addColumns([count])
      ..where(
        _ownedBy(MediaOwnerKind.site, siteId) &
            VisibilityFilter.tripMediaVisibleTo(_db, _db.media, diverId),
      );
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  /// Get all documents and photos attached to a piece of equipment, oldest
  /// first (issue #1517). Ordered by createdAt rather than takenAt: an
  /// invoice's "taken" stamp is the moment it was attached, which carries no
  /// meaning, while the attach order is the order the diver filed them in.
  ///
  /// Id breaks the ties, and it is load-bearing rather than decorative:
  /// created_at is stored to the MILLISECOND and DocumentImportService stamps
  /// DateTime.now() per file inside its loop, so one picker selection of
  /// several documents routinely lands them in the same millisecond. SQLite
  /// leaves tied ordering undefined, so without this the diver's document
  /// list reshuffles between runs and between devices.
  Future<List<domain.MediaItem>> getMediaForEquipment(
    String equipmentId,
  ) async {
    try {
      final query = _db.select(_db.media)
        ..where((t) => _ownedBy(MediaOwnerKind.equipment, equipmentId))
        ..orderBy([
          (t) => OrderingTerm.asc(t.createdAt),
          (t) => OrderingTerm.asc(t.id),
        ]);
      final rows = await query.get();
      return await withOwners(_db, [for (final r in rows) mediaItemFromRow(r)]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get media for equipment: $equipmentId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Count of media attached to a piece of equipment (badges/headers).
  Future<int> getMediaCountForEquipment(String equipmentId) async {
    final count = _db.media.id.count();
    final query = _db.selectOnly(_db.media)
      ..addColumns([count])
      ..where(_ownedBy(MediaOwnerKind.equipment, equipmentId));
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  /// [getMediaById] for many ids, in chunks; ids with no row are left out.
  Future<List<domain.MediaItem>> getMediaByIds(List<String> ids) async {
    final items = <domain.MediaItem>[];
    for (final chunk in seriesIdChunks(ids, size: 500)) {
      final rows = await (_db.select(_db.media).join([
        leftOuterJoin(_db.mediaEnrichment, enrichmentJoinOn(_db)),
      ])..where(_db.media.id.isIn(chunk))).get();
      for (final row in rows) {
        items.add(
          mediaItemFromRow(
            row.readTable(_db.media),
            row.readTableOrNull(_db.mediaEnrichment),
          ),
        );
      }
    }
    return withOwners(_db, items);
  }

  /// Get single media item by ID
  /// Includes enrichment data (depth, temperature) if available
  Future<domain.MediaItem?> getMediaById(String id) async {
    try {
      final query = _db.select(_db.media).join([
        leftOuterJoin(_db.mediaEnrichment, enrichmentJoinOn(_db)),
      ])..where(_db.media.id.equals(id));

      final row = await query.getSingleOrNull();
      if (row == null) return null;

      final mediaRow = row.readTable(_db.media);
      final enrichmentRow = row.readTableOrNull(_db.mediaEnrichment);
      return await withOwnersOne(
        _db,
        mediaItemFromRow(mediaRow, enrichmentRow),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get media by id: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Newest photos and videos across all dives, ordered by takenAt
  /// descending. Signatures and documents are excluded: they are attachments
  /// rather than things a diver browses by recency. Media not attached to a
  /// dive is excluded too, because the dashboard ribbon links each tile to
  /// its dive and an unattached item would render as a dead tile. Backs the
  /// dashboard media ribbon.
  ///
  /// [diverId] limits the result to media on that diver's dives, so a
  /// secondary diver never sees another profile's photos. Null leaves the
  /// query unscoped, matching every other diver-scoped repository.
  Future<List<domain.MediaItem>> getRecentMedia({
    int limit = 12,
    String? diverId,
  }) async {
    try {
      final browsableTypes = [
        mediaTypeToDbString(domain.MediaType.photo),
        mediaTypeToDbString(domain.MediaType.video),
      ];
      // On a dive, and for a diver on one of that diver's dives.
      final onDive = diverId == null
          ? MediaOwnerLinkRepository.hasOwnerOfKind(_db, MediaOwnerKind.dive)
          : MediaOwnerLinkRepository.ownedByQuery(
              _db,
              MediaOwnerKind.dive,
              _db.selectOnly(_db.dives)
                ..addColumns([_db.dives.id])
                ..where(_db.dives.diverId.equals(diverId)),
            );
      final query =
          _db.select(_db.media).join([
              leftOuterJoin(_db.mediaEnrichment, enrichmentJoinOn(_db)),
            ])
            ..where(_db.media.fileType.isIn(browsableTypes) & onDive)
            ..orderBy([OrderingTerm.desc(_db.media.takenAt)])
            ..limit(limit);

      final rows = await query.get();
      return await withOwners(_db, [
        for (final row in rows)
          mediaItemFromRow(
            row.readTable(_db.media),
            row.readTableOrNull(_db.mediaEnrichment),
          ),
      ]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get recent media',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Returns the device ID to record on a new MediaItem, or null if the
  /// source type is device-portable (URL, manifest, signature, store).
  ///
  /// Gallery rows record this device: its stored asset id loads only here,
  /// and the gallery resolver lets only the origin device call a failed
  /// search notFound (media sync program spec 6.1). Dropping this stamp
  /// would leave every new gallery row unorphanable, on every device.
  ///
  /// Caller-provided originDeviceId is always preserved.
  Future<String?> _effectiveOriginDeviceId(domain.MediaItem item) async {
    if (item.originDeviceId != null) return item.originDeviceId;
    return _originFor(item.sourceType);
  }

  /// This device's id for a source only this device can resolve, else null.
  /// Every write that points a row at such a source (a new link, a repair
  /// relink) records it, so the origin always names the device that holds
  /// the address.
  Future<String?> _originFor(MediaSourceType sourceType) async {
    switch (sourceType) {
      case MediaSourceType.localFile:
      case MediaSourceType.serviceConnector:
      // Only the linking device holds the stored asset id, and only its
      // failed search may call the photo gone (media sync program spec 6.1).
      case MediaSourceType.platformGallery:
        return _syncRepository.getDeviceId();
      case MediaSourceType.networkUrl:
      case MediaSourceType.manifestEntry:
      case MediaSourceType.signature:
      // Cloud-backed rows resolve through the store on every device.
      case MediaSourceType.mediaStore:
        return null;
    }
  }

  /// Create new media, generate UUID if id is empty
  Future<domain.MediaItem> createMedia(domain.MediaItem item) async {
    try {
      _log.info('Creating media: "${item.filePath}"');
      final id = item.id.isEmpty ? _uuid.v4() : item.id;
      final now = DateTime.now();
      final effectiveDeviceId = await _effectiveOriginDeviceId(item);

      // The row and its owners land together (issue #5272).
      await _db.transaction(() async {
        await _db
            .into(_db.media)
            .insert(
              MediaCompanion(
                id: Value(id),
                observationId: Value(item.observationId),
                filePath: Value(item.filePath ?? ''),
                fileType: Value(mediaTypeToDbString(item.mediaType)),
                platformAssetId: Value(item.platformAssetId),
                originalFilename: Value(item.originalFilename),
                latitude: Value(item.latitude),
                longitude: Value(item.longitude),
                takenAt: Value(item.takenAt.millisecondsSinceEpoch),
                width: Value(item.width),
                height: Value(item.height),
                durationSeconds: Value(item.durationSeconds),
                caption: Value(item.caption),
                isFavorite: Value(item.isFavorite),
                thumbnailGeneratedAt: Value(
                  item.thumbnailGeneratedAt?.millisecondsSinceEpoch,
                ),
                lastVerifiedAt: Value(
                  item.lastVerifiedAt?.millisecondsSinceEpoch,
                ),
                isOrphaned: Value(item.isOrphaned),
                signerId: Value(item.signerId),
                signerName: Value(item.signerName),
                imageData: Value(item.imageData),
                sourceType: Value(item.sourceType.name),
                localPath: Value(item.localPath),
                bookmarkRef: Value(item.bookmarkRef),
                url: Value(item.url),
                subscriptionId: Value(item.subscriptionId),
                entryKey: Value(item.entryKey),
                connectorAccountId: Value(item.connectorAccountId),
                remoteAssetId: Value(item.remoteAssetId),
                originDeviceId: Value(effectiveDeviceId),
                cloudAssetId: Value(item.cloudAssetId),
                contentHash: Value(item.contentHash),
                contentSizeBytes: Value(item.contentSizeBytes),
                remoteUploadedAt: Value(
                  item.remoteUploadedAt?.millisecondsSinceEpoch,
                ),
                remoteThumbUploadedAt: Value(
                  item.remoteThumbUploadedAt?.millisecondsSinceEpoch,
                ),
                compressedLevel: Value(item.compressedLevel),
                compressedSizeBytes: Value(item.compressedSizeBytes),
                remoteCompressedUploadedAt: Value(
                  item.remoteCompressedUploadedAt?.millisecondsSinceEpoch,
                ),
                remoteStoreId: Value(item.remoteStoreId),
                retainInLibrary: Value(item.retainInLibrary),
                manualElapsedSeconds: Value(item.manualElapsedSeconds),
                siteCategory: Value(item.siteCategory?.storageKey),
                displaySize: Value(item.displaySizeOverride?.storageKey),
                colorAdjustment: Value(item.colorAdjustment?.toJsonString()),
                createdAt: Value(now.millisecondsSinceEpoch),
                updatedAt: Value(now.millisecondsSinceEpoch),
              ),
            );
        await _owners.addAll(id, item.owners);
      });

      await _syncRepository.markRecordPending(
        entityType: 'media',
        recordId: id,
        localUpdatedAt: now.millisecondsSinceEpoch,
        // A new row's facts start under its own first clock (spec 5.1).
        alsoStamp: SyncFactGroups.of('media'),
      );
      SyncEventBus.notifyLocalChange();

      _log.info('Created media with id: $id');
      return item.copyWith(
        id: id,
        createdAt: now,
        updatedAt: now,
        originDeviceId: effectiveDeviceId,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create media: "${item.filePath}"',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Pins [id] to [elapsedSeconds] from its dive's start, or clears the pin
  /// with null so the position derives from the capture time again
  /// (issue #1090).
  ///
  /// Writes only the pin and updatedAt, so a stale caller snapshot cannot
  /// clobber any other column. The enrichment row is NOT rewritten here:
  /// [DiveMediaEnricher] is the one writer of enrichment and reads the pin
  /// on its next pass, which callers trigger right after this returns.
  Future<void> setManualElapsedSeconds(String id, int? elapsedSeconds) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(_db.media)..where((t) => t.id.equals(id))).write(
        MediaCompanion(
          manualElapsedSeconds: Value(elapsedSeconds),
          updatedAt: Value(now),
        ),
      );
      _log.info('Set manual elapsed for media $id: $elapsedSeconds');

      await _syncRepository.markRecordPending(
        entityType: 'media',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set manual elapsed for media: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Writes [item]'s user fields over the stored row and takes the row
  /// clock, which is what a user edit is.
  ///
  /// Writes no fact column at all: not the upload stamps, not the
  /// verification flag or date. Every caller patches a row it read earlier,
  /// so a stamp or a verdict landing in between would be rolled back by
  /// this write, and the rollback would then travel under a fresh group
  /// clock and beat the observation it erased (media sync program spec
  /// 5.1). Those columns belong to the narrow writers:
  /// [stampContentIdentity], [stampRemoteUploaded] and friends for the
  /// upload group, [markOrphaned], [markAsVerified] and [stampVerification]
  /// for the verification group.
  Future<void> updateMedia(domain.MediaItem item) async {
    try {
      _log.info('Updating media: ${item.id}');
      final now = DateTime.now().millisecondsSinceEpoch;
      // One transaction over the write and the stamp, so a crash cannot
      // leave the row written and unpublished. It reads nothing: the fact
      // columns this used to diff are simply not written here any more,
      // which is what actually stops a stale caller snapshot rolling back a
      // concurrent stamp (media sync program spec 5.1).
      await _db.transaction(() async {
        await (_db.update(_db.media)..where((t) => t.id.equals(item.id))).write(
          // Owners are link rows, written by their own writers
          // (MediaOwnerLinkRepository), never from a caller's snapshot.
          MediaCompanion(
            filePath: Value(item.filePath ?? ''),
            fileType: Value(mediaTypeToDbString(item.mediaType)),
            platformAssetId: Value(item.platformAssetId),
            originalFilename: Value(item.originalFilename),
            latitude: Value(item.latitude),
            longitude: Value(item.longitude),
            takenAt: Value(item.takenAt.millisecondsSinceEpoch),
            width: Value(item.width),
            height: Value(item.height),
            durationSeconds: Value(item.durationSeconds),
            caption: Value(item.caption),
            isFavorite: Value(item.isFavorite),
            thumbnailGeneratedAt: Value(
              item.thumbnailGeneratedAt?.millisecondsSinceEpoch,
            ),
            // The verification facts are absent for the same reason as the
            // upload facts below: this is a whole-row write from a snapshot
            // the caller read earlier, so a verifier that ran in between
            // would be rolled back, and the rollback would then carry a
            // fresh verification clock and beat a peer's newer observation.
            // A caller that means to change them uses markOrphaned,
            // markAsVerified or stampVerification.
            signerId: Value(item.signerId),
            signerName: Value(item.signerName),
            imageData: Value(item.imageData),
            sourceType: Value(item.sourceType.name),
            localPath: Value(item.localPath),
            bookmarkRef: Value(item.bookmarkRef),
            url: Value(item.url),
            subscriptionId: Value(item.subscriptionId),
            entryKey: Value(item.entryKey),
            connectorAccountId: Value(item.connectorAccountId),
            remoteAssetId: Value(item.remoteAssetId),
            originDeviceId: Value(item.originDeviceId),
            // The upload facts are absent on purpose. They are written only
            // by the narrow stampers the pipeline and the worker call, and
            // every caller here patches a row it read earlier: a stamp
            // landing in between is present in the row but absent from the
            // caller's snapshot, so writing them back would roll the upload
            // live back and, worse, hand the rollback a fresh upload clock
            // that beats the stamp it erased (media sync program spec 5.1).
            // A caller that really means to change them uses
            // stampContentIdentity, stampRemoteUploaded and friends, or
            // convertToCloudBacked. The cloud asset id is absent for the
            // same reason: the gallery cloud id backfill stamps it narrowly.
            retainInLibrary: Value(item.retainInLibrary),
            manualElapsedSeconds: Value(item.manualElapsedSeconds),
            siteCategory: Value(item.siteCategory?.storageKey),
            displaySize: Value(item.displaySizeOverride?.storageKey),
            // colorAdjustment is left out: MediaColorAdjustmentRepository owns it,
            // so a stale snapshot written back here cannot roll it back (#3520).
            updatedAt: Value(now),
          ),
        );

        // The row clock alone. This writer touches no fact column now, so
        // every call is a user edit and no group clock is owed; a caller
        // that means to change a fact uses the narrow writer for it.
        await _syncRepository.markRecordPending(
          entityType: 'media',
          recordId: item.id,
          localUpdatedAt: now,
        );
      });
      SyncEventBus.notifyLocalChange();
      _log.info('Updated media: ${item.id}');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update media: ${item.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Delete media and log deletion for sync
  Future<void> deleteMedia(String id) async {
    try {
      _log.info('Deleting media: $id');
      await _db.transaction(() async {
        await _speciesTags.removeTagsOf([id]);
        await _dropEnrichmentRows([id]);
        await _tagLinks.deleteLinksFor([id]);
        await _people.deleteForMedia([id]);
        await _gear.deleteForMedia([id]);
        await (_db.delete(_db.media)..where((t) => t.id.equals(id))).go();
        await _syncRepository.logDeletion(entityType: 'media', recordId: id);
      });
      SyncEventBus.notifyLocalChange();
      _log.info('Deleted media: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete media: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Delete multiple media items in a single transaction.
  /// Logs each deletion for sync tracking.
  ///
  /// [keepIf], when given, is asked about each row as it stands inside the
  /// same transaction, and a row it keeps is neither deleted nor
  /// tombstoned. That makes a caller's "is this row still doomed?" check
  /// atomic with the delete: one made earlier, outside the transaction, can
  /// be overtaken by a relink before the delete runs.
  ///
  /// Returns the ids actually deleted: [ids] less any row [keepIf] kept.
  Future<List<String>> deleteMultipleMedia(
    List<String> ids, {
    bool Function(MediaData row, MediaOwners owners)? keepIf,
  }) => _deleteMultipleMedia(ids, keepIf: keepIf);

  /// [deleteMultipleMedia] that spares every id [spared] returns, read
  /// inside the same transaction: for a rule that needs its own queries,
  /// such as the orphan sweep's [getSweepableOrphanIds].
  Future<List<String>> deleteMultipleMediaSparing(
    List<String> ids, {
    required Future<Set<String>> Function() spared,
  }) => _deleteMultipleMedia(ids, spared: spared);

  Future<List<String>> _deleteMultipleMedia(
    List<String> ids, {
    bool Function(MediaData row, MediaOwners owners)? keepIf,
    Future<Set<String>> Function()? spared,
  }) async {
    if (ids.isEmpty) return const [];
    try {
      _log.info('Deleting ${ids.length} media items');
      final deleted = await _db.transaction(() async {
        var targets = ids;
        if (keepIf != null || spared != null) {
          final spare = await spared?.call() ?? const <String>{};
          targets = [];
          for (final chunk in seriesIdChunks(ids)) {
            final owners = await _owners.ownersOfMany(chunk);
            for (final row in await (_db.select(
              _db.media,
            )..where((t) => t.id.isIn(chunk))).get()) {
              if (spare.contains(row.id)) continue;
              if (keepIf?.call(row, owners[row.id] ?? MediaOwners.none) ??
                  false) {
                continue;
              }
              targets.add(row.id);
            }
          }
          if (targets.isEmpty) return const <String>[];
        }
        // Species tags first, by the untag rule: the cascade would drop
        // them and leave the sightings they logged (issue #5845).
        await _speciesTags.removeTagsOf(targets);
        // Before the parents: the enrichment rows would otherwise vanish on
        // the FK cascade, which removes them without logging anything. See
        // [_dropEnrichmentRows] for why the tombstone matters.
        await _dropEnrichmentRows(targets);
        // The tag links likewise (issue #1970), people tags (#1745) and
        // gear links (#5046).
        await _tagLinks.deleteLinksFor(targets);
        await _people.deleteForMedia(targets);
        await _gear.deleteForMedia(targets);
        for (final id in targets) {
          await (_db.delete(_db.media)..where((t) => t.id.equals(id))).go();
          await _syncRepository.logDeletion(entityType: 'media', recordId: id);
        }
        return targets;
      });
      // What the transaction removed: a row [keepIf] or [spared] kept
      // changed nothing.
      if (deleted.isNotEmpty) SyncEventBus.notifyLocalChange();
      _log.info('Deleted ${deleted.length} media items');
      return deleted;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete multiple media',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Mark media as orphaned (photo deleted from gallery)
  Future<void> markAsOrphaned(String id) async {
    try {
      _log.info('Marking media as orphaned: $id');
      final now = DateTime.now().millisecondsSinceEpoch;

      // Hoisted: the write below is guarded on the flag actually
      // moving, and SubscriptionPoller reaches these for every manifest
      // entry on every poll, so a row that was not written must not
      // announce a local change and wake the sync check for nothing.
      var wrote = false;
      // One transaction: the flag and the clock that orders it must
      // not be able to come apart (media sync program spec 5.1).
      await _db.transaction(() async {
        final rowsWritten =
            await (_db.update(_db.media)
                  ..where((t) => t.id.equals(id) & t.isOrphaned.equals(false)))
                .write(
                  MediaCompanion(
                    isOrphaned: const Value(true),
                    updatedAt: Value(now),
                  ),
                );
        if (rowsWritten == 0) return;

        if (rowsWritten == 0) return;
        wrote = true;
        await _syncRepository.markFactsPending(
          entityType: 'media',
          recordId: id,
          localUpdatedAt: now,
          group: SyncFactGroups.mediaVerification,
        );
      });
      if (!wrote) return;
      SyncEventBus.notifyLocalChange();
      _log.info('Marked media as orphaned: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to mark media as orphaned: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Mark media as verified (photo still exists)
  Future<void> markAsVerified(String id) async {
    try {
      _log.info('Marking media as verified: $id');
      final now = DateTime.now().millisecondsSinceEpoch;

      // Hoisted: an early return below leaves the transaction, not the
      // method, and a row that was not written must not announce a
      // local change. SubscriptionPoller calls markOrphaned for every
      // entry on every poll.
      var wrote = false;
      // One transaction: the flag and the clock that orders it must
      // not be able to come apart (media sync program spec 5.1).
      await _db.transaction(() async {
        final flagMoved =
            await (_db.update(
              _db.media,
            )..where((t) => t.id.equals(id) & t.isOrphaned.equals(true))).write(
              MediaCompanion(
                isOrphaned: const Value(false),
                lastVerifiedAt: Value(now),
                updatedAt: Value(now),
              ),
            ) >
            0;
        if (!flagMoved) {
          // The check date is a local observation (spec 5.2), so nothing
          // here becomes publishable and the sync check is left asleep.
          // The media queries watch the table and see the write itself.
          await (_db.update(_db.media)..where((t) => t.id.equals(id))).write(
            MediaCompanion(lastVerifiedAt: Value(now), updatedAt: Value(now)),
          );
          return;
        }

        // Reached only when the flag moved and is being published.
        wrote = true;
        await _syncRepository.markFactsPending(
          entityType: 'media',
          recordId: id,
          localUpdatedAt: now,
          group: SyncFactGroups.mediaVerification,
        );
      });
      if (!wrote) return;
      SyncEventBus.notifyLocalChange();
      _log.info('Marked media as verified: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to mark media as verified: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Whether any attachable media exists (signatures excluded). Cheap
  /// EXISTS probe for setup/status surfaces.
  Future<bool> hasAnyMedia() async {
    // Excludes every signature spelling, not just the instructor one, so a
    // logbook whose only media rows are buddy signatures still reports empty.
    final placeholders = List.filled(
      kSignatureFileTypes.length,
      '?',
    ).join(', ');
    final row = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM media '
          'WHERE file_type NOT IN ($placeholders)) AS present',
          variables: kSignatureFileTypes.map(Variable.withString).toList(),
        )
        .getSingle();
    return row.read<int>('present') == 1;
  }

  /// Get all media items with the given [sourceType].
  /// Includes enrichment data (depth, temperature) if available.
  ///
  /// Used by Settings → Media Sources subsections to enumerate items per
  /// source type (e.g., the Local files diagnostics view counts orphaned
  /// vs. available items here).
  Future<List<domain.MediaItem>> getAllBySourceType(
    MediaSourceType sourceType,
  ) => getAllBySourceTypes({sourceType});

  /// Every row of the given source types, or every row when [sourceTypes] is
  /// null.
  ///
  /// Null rather than defaulting to "all types" so a caller cannot sweep the
  /// whole library by forgetting an argument: asking for everything has to be
  /// written down.
  Future<List<domain.MediaItem>> getAllBySourceTypes(
    Set<MediaSourceType>? sourceTypes,
  ) async {
    // Null means every row; an EMPTY set means none, and asking the database
    // to prove that is pointless. Not a correctness guard (SQLite accepts the
    // `IN ()` an empty list compiles to and matches nothing), but it matches
    // partitionMediaForDiveDeletion's convention and keeps the null-versus-
    // empty distinction obvious at the top of the method, where getting it
    // backwards would sweep the whole library instead of none of it.
    if (sourceTypes != null && sourceTypes.isEmpty) {
      return const <domain.MediaItem>[];
    }
    try {
      final query = _db.select(_db.media).join([
        leftOuterJoin(_db.mediaEnrichment, enrichmentJoinOn(_db)),
      ]);
      if (sourceTypes != null) {
        query.where(
          _db.media.sourceType.isIn(sourceTypes.map((t) => t.name).toList()),
        );
      }

      final rows = await query.get();
      return await withOwners(_db, [
        for (final row in rows)
          mediaItemFromRow(
            row.readTable(_db.media),
            row.readTableOrNull(_db.mediaEnrichment),
          ),
      ]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get media by source types: '
        '${sourceTypes?.map((t) => t.name).join(',') ?? 'all'}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get all media items belonging to a specific manifest subscription.
  ///
  /// Used by [SubscriptionPoller] to diff existing rows against a freshly
  /// fetched manifest. Filtered on `subscription_id` to avoid scanning the
  /// full `manifestEntry` source-type set when many subscriptions share the
  /// device.
  Future<List<domain.MediaItem>> getAllBySubscription(
    String subscriptionId,
  ) async {
    try {
      // One row per photo, with its first dive's enrichment, and the
      // records it is on (issue #5272).
      final query = _db.select(_db.media).join([
        leftOuterJoin(_db.mediaEnrichment, enrichmentJoinOn(_db)),
      ])..where(_db.media.subscriptionId.equals(subscriptionId));

      final rows = await query.get();
      return await withOwners(_db, [
        for (final row in rows)
          mediaItemFromRow(
            row.readTable(_db.media),
            row.readTableOrNull(_db.mediaEnrichment),
          ),
      ]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get media by subscription: $subscriptionId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Manifest rows at one of [urls] whose subscription is gone: deleted (a
  /// tombstone says so), or never set. Keyed by URL; where several rows
  /// share one, the oldest wins.
  ///
  /// Deleting a subscription keeps its rows on purpose (their dive links,
  /// notes and edits are the user's), so subscribing to the same feed again
  /// finds them here and takes them over instead of importing each one a
  /// second time.
  Future<Map<String, domain.MediaItem>> getDetachedManifestEntriesByUrl(
    Iterable<String> urls,
  ) async {
    final wanted = urls.toSet().toList();
    final found = <String, domain.MediaItem>{};
    if (wanted.isEmpty) return found;
    try {
      // Deleted, not merely absent: a row whose subscription has not synced
      // to this device yet is still owned, and taking it over would move it
      // away from that subscription on its own device too. The tombstone a
      // delete logs is the proof.
      final liveSubscriptions = _db.selectOnly(_db.mediaSubscriptions)
        ..addColumns([_db.mediaSubscriptions.id]);
      final deletedSubscriptions = _db.selectOnly(_db.deletionLog)
        ..addColumns([_db.deletionLog.recordId])
        ..where(_db.deletionLog.entityType.equals('mediaSubscriptions'));
      const chunkSize = 500;
      for (var i = 0; i < wanted.length; i += chunkSize) {
        final chunk = wanted.sublist(
          i,
          i + chunkSize > wanted.length ? wanted.length : i + chunkSize,
        );
        final query = _db.select(_db.media)
          ..where(
            (t) =>
                t.sourceType.equals('manifestEntry') &
                t.url.isIn(chunk) &
                (t.subscriptionId.isNull() |
                    (t.subscriptionId.isInQuery(deletedSubscriptions) &
                        t.subscriptionId.isNotInQuery(liveSubscriptions))),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]);
        for (final row in await query.get()) {
          final url = row.url;
          if (url == null) continue;
          found.putIfAbsent(url, () => mediaItemFromRow(row, null));
        }
      }
      // With the records each is on (issue #5272).
      final owned = await withOwners(_db, found.values.toList());
      return {for (final m in owned) m.url!: m};
    } catch (e, stackTrace) {
      _log.error(
        'Failed to find detached manifest entries',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Moves detached manifest rows under [subscriptionId], each with the
  /// entry key the subscription's manifest gives it. Only the ownership
  /// columns change; the dive link and everything the user added stay. Null
  /// gives a row back that no subscription held.
  Future<void> adoptManifestEntries(
    Map<String, String> entryKeyByMediaId,
    String? subscriptionId,
  ) async {
    if (entryKeyByMediaId.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      await _db.transaction(() async {
        for (final MapEntry(key: id, value: entryKey)
            in entryKeyByMediaId.entries) {
          await (_db.update(_db.media)..where((t) => t.id.equals(id))).write(
            MediaCompanion(
              subscriptionId: Value(subscriptionId),
              entryKey: Value(entryKey),
              updatedAt: Value(now),
            ),
          );
          await _syncRepository.markRecordPending(
            entityType: 'media',
            recordId: id,
            localUpdatedAt: now,
          );
        }
      });
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to adopt manifest entries into $subscriptionId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Set the `is_orphaned` flag on a media row.
  ///
  /// Unlike [markAsOrphaned] (which always sets to true and is the v1
  /// gallery-deletion handler), this accepts an explicit boolean so the
  /// [SubscriptionPoller] can flip rows back to non-orphaned when a
  /// previously-removed manifest entry reappears.
  /// [ifLastVerifiedAt] makes this a compare-and-set on the verification
  /// stamp: the row is written only while it still carries the date the
  /// caller saw. Pass it when deciding from a snapshot a verifier could
  /// have overtaken, because the flag guard below cannot see that. A
  /// verifier that RE-CONFIRMS the flag leaves it exactly where the
  /// snapshot found it and moves only the date, so without this the clear
  /// would reverse a fresher, better-informed verdict. Absent means the
  /// caller is the only writer and no comparison is wanted.
  Future<void> markOrphaned(
    String id,
    bool isOrphaned, {
    Value<DateTime?> ifLastVerifiedAt = const Value.absent(),
  }) async {
    try {
      _log.info('Setting isOrphaned=$isOrphaned for media: $id');
      final now = DateTime.now().millisecondsSinceEpoch;
      final expected = ifLastVerifiedAt.present
          ? ifLastVerifiedAt.value?.millisecondsSinceEpoch
          : null;

      // Hoisted: an early return below leaves the transaction, not the
      // method, and a row that was not written must not announce a
      // local change. SubscriptionPoller calls markOrphaned for every
      // entry on every poll.
      var wrote = false;
      // One transaction: the flag and the clock that orders it must
      // not be able to come apart (media sync program spec 5.1).
      await _db.transaction(() async {
        final rowsWritten =
            await (_db.update(_db.media)..where((t) {
                  // Matching on the OPPOSITE flag makes this a no-op when the
                  // row already agrees. SubscriptionPoller calls this for
                  // every entry on every poll, so without the guard a healthy
                  // library would take a fresh verification clock each time
                  // and re-export its snapshot over a peer's newer
                  // observation (media sync program spec 5.1).
                  final match =
                      t.id.equals(id) & t.isOrphaned.equals(!isOrphaned);
                  if (!ifLastVerifiedAt.present) return match;
                  return match &
                      (expected == null
                          ? t.lastVerifiedAt.isNull()
                          : t.lastVerifiedAt.equals(expected));
                }))
                .write(
                  MediaCompanion(
                    isOrphaned: Value(isOrphaned),
                    updatedAt: Value(now),
                  ),
                );
        if (rowsWritten == 0) return;
        wrote = true;

        await _syncRepository.markFactsPending(
          entityType: 'media',
          recordId: id,
          localUpdatedAt: now,
          group: SyncFactGroups.mediaVerification,
        );
      });
      if (!wrote) return;
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set isOrphaned for media: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Writes the orphan flag and the verification stamp together, and nothing
  /// else.
  ///
  /// Deliberately NOT [updateMedia], which writes every column from the
  /// caller's snapshot. The passive reconciliation path is driven by grid
  /// tiles, and a tile's snapshot comes from a FutureProvider that an
  /// upload's stamp write does not invalidate, so it goes stale the moment an
  /// upload completes. A full-row write from there would silently roll back
  /// `remoteUploadedAt` and anything else that changed since the tile built.
  ///
  /// Differs from [markOrphaned] only by also stamping `lastVerifiedAt`,
  /// which the callers of this one have actually earned: they checked.
  ///
  /// Idempotent: the UPDATE is guarded on the flag actually differing, and
  /// the sync record is only marked pending when a row was written.
  ///
  /// Deliberately enforced HERE rather than left to the caller.
  /// `reconciledOrphanFlag` compares against the caller's snapshot, and a grid
  /// tile's snapshot can lag the row it describes, so a stale caller can ask
  /// for a state the row already holds. Since every write here is sync-visible
  /// through [markRecordPending], letting that through would queue redundant
  /// sync work for an item nothing changed about. The consumers that feed
  /// tiles do refresh on media-table ticks today, but that makes this a race
  /// window rather than a guarantee, and the guarantee belongs at the layer
  /// that owns the row.
  Future<void> markVerified(
    String id, {
    required bool isOrphaned,
    required DateTime verifiedAt,
  }) => _markVerified(id, isOrphaned: isOrphaned, verifiedAt: verifiedAt);

  /// [markVerified], written only while the row still points at the photo
  /// library asset [platformAssetId] (issue #5332).
  ///
  /// A check behind a cached Photos thumbnail runs after the thumbnail was
  /// served, and the row can be relinked to another photo meanwhile. Its
  /// verdict is about the photo it checked, so the guard sits in the same
  /// UPDATE as the flag: no window between reading the row and writing it.
  Future<void> markVerifiedWhileLinkedTo(
    String id, {
    required String platformAssetId,
    required bool isOrphaned,
    required DateTime verifiedAt,
  }) => _markVerified(
    id,
    isOrphaned: isOrphaned,
    verifiedAt: verifiedAt,
    platformAssetId: platformAssetId,
  );

  Future<void> _markVerified(
    String id, {
    required bool isOrphaned,
    required DateTime verifiedAt,
    String? platformAssetId,
  }) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;

      // Hoisted: an early return below leaves the transaction, not the
      // method, and a row that was not written must not announce a
      // local change. SubscriptionPoller calls markOrphaned for every
      // entry on every poll.
      var wrote = false;
      // One transaction: the flag and the clock that orders it must
      // not be able to come apart (media sync program spec 5.1).
      await _db.transaction(() async {
        final rowsWritten =
            await (_db.update(_db.media)..where(
                  // Matching on the OPPOSITE flag is what makes this a no-op
                  // when the row already agrees.
                  (t) =>
                      t.id.equals(id) &
                      t.isOrphaned.equals(!isOrphaned) &
                      (platformAssetId == null
                          ? const Constant(true)
                          : t.platformAssetId.equals(platformAssetId)),
                ))
                .write(
                  MediaCompanion(
                    isOrphaned: Value(isOrphaned),
                    lastVerifiedAt: Value(verifiedAt.millisecondsSinceEpoch),
                    updatedAt: Value(now),
                  ),
                );
        if (rowsWritten == 0) return;
        wrote = true;
        _log.info('Marked media verified: $id (isOrphaned=$isOrphaned)');

        await _syncRepository.markFactsPending(
          entityType: 'media',
          recordId: id,
          localUpdatedAt: now,
          group: SyncFactGroups.mediaVerification,
        );
      });
      if (!wrote) return;
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to mark media verified: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Records the outcome of an explicit check on one row: `lastVerifiedAt`
  /// always, and the orphan flag only when the check actually learned it
  /// ([isOrphaned] non-null).
  ///
  /// Narrow for the same reason [markVerified] is. `MediaItemVerifier`'s
  /// callers hold a snapshot of the row, and an upload that completes after
  /// the snapshot was taken stamps `remoteUploadedAt` on the row; a whole-row
  /// write from the snapshot ([updateMedia]) would roll that stamp back to
  /// null, and the pending mark would then sync the rollback fleet-wide.
  ///
  /// Always records the date, but publishes only when the flag moves: the
  /// date is this device's own observation of when it last looked, and it
  /// stays local until something stamps the verification group, which only
  /// a real flag change does (spec 5.2). A peer can therefore show an older
  /// "last checked" indefinitely for a row whose every check confirms what
  /// it already said. That is the intended trade: the alternative is a
  /// library-wide publish every time a user presses Check all. The media
  /// health report shows this device's own value, which is the one a
  /// support thread needs. Like [markVerified], a row that is
  /// gone by the time the check lands (deleted during a Check all media
  /// pass) gets no pending record pointing at nothing.
  Future<void> stampVerification(
    String id, {
    required DateTime verifiedAt,
    bool? isOrphaned,
  }) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      // Two writes, because they mean different things (media sync program
      // spec 5.2). The flag is a synced fact and is guarded on actually
      // moving: a Check all pass over a healthy library would otherwise
      // publish every row it confirmed. The date is this device's own
      // observation of when it last looked, so it is recorded without a
      // clock. It does not travel on the row's next edit either: that edit
      // moves the row clock, and the merge compares each fact group on its
      // own clock, so a peer with an equal or newer verification clock keeps
      // its own date. Local until the flag moves, by design.
      // Hoisted: an early return below leaves the transaction, not the
      // method, and a row that was not written must not announce a
      // local change. SubscriptionPoller calls markOrphaned for every
      // entry on every poll.
      var wrote = false;
      // One transaction: the flag and the clock that orders it must
      // not be able to come apart (media sync program spec 5.1).
      await _db.transaction(() async {
        var flagMoved = false;
        if (isOrphaned != null) {
          flagMoved =
              await (_db.update(_db.media)..where(
                    (t) => t.id.equals(id) & t.isOrphaned.equals(!isOrphaned),
                  ))
                  .write(
                    MediaCompanion(
                      isOrphaned: Value(isOrphaned),
                      lastVerifiedAt: Value(verifiedAt.millisecondsSinceEpoch),
                      updatedAt: Value(now),
                    ),
                  ) >
              0;
        }
        if (!flagMoved) {
          // The check date is a local observation (spec 5.2), so nothing
          // here becomes publishable and the sync check is left asleep.
          // A Check all pass reaches this for every healthy row; waking it
          // each time would schedule a network sync with nothing to send.
          await (_db.update(_db.media)..where((t) => t.id.equals(id))).write(
            MediaCompanion(
              lastVerifiedAt: Value(verifiedAt.millisecondsSinceEpoch),
              updatedAt: Value(now),
            ),
          );
          return;
        }
        // Reached only when the flag moved and is being published.
        wrote = true;
        await _syncRepository.markFactsPending(
          entityType: 'media',
          recordId: id,
          localUpdatedAt: now,
          group: SyncFactGroups.mediaVerification,
        );
      });
      if (!wrote) return;
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to stamp verification: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Rows this device imported that carry the "missing" flag.
  ///
  /// Feeds the one-time origin republish: before the origin-device fix a
  /// peer could flag a row it never had, and that flag synced back to the
  /// device that does have the file. Re-checking these here is the only way
  /// to find out; a peer's rows are that peer's to judge.
  Future<List<domain.MediaItem>> getOrphanedMediaOwnedBy(
    String deviceId,
  ) async {
    try {
      final query =
          _db.select(_db.media).join([
            leftOuterJoin(_db.mediaEnrichment, enrichmentJoinOn(_db)),
          ])..where(
            _db.media.isOrphaned.equals(true) &
                _db.media.originDeviceId.equals(deviceId),
          );
      final rows = await query.get();
      return await withOwners(_db, [
        for (final row in rows)
          mediaItemFromRow(
            row.readTable(_db.media),
            row.readTableOrNull(_db.mediaEnrichment),
          ),
      ]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get orphaned media for device $deviceId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Ids of rows this device imported that carry any media store stamp.
  ///
  /// These are the rows whose stamps a peer may have dropped (the
  /// pending-skip in sync's merge); republishing them hands the stamps back.
  Future<List<String>> getStoreStampedMediaIdsOwnedBy(String deviceId) async {
    final id = _db.media.id;
    final query = _db.selectOnly(_db.media)
      ..addColumns([id])
      ..where(
        _db.media.originDeviceId.equals(deviceId) &
            (_db.media.remoteUploadedAt.isNotNull() |
                _db.media.remoteThumbUploadedAt.isNotNull() |
                _db.media.remoteCompressedUploadedAt.isNotNull()),
      );
    final rows = await query.get();
    return [for (final row in rows) row.read(id)!];
  }

  /// Documents with a thumb in the store that this device can read: its own,
  /// or from before origin tracking. [PdfThumbRefreshSweep] renders these
  /// again; a row another device imported is that device's to render.
  Future<List<domain.MediaItem>> getDocumentsWithStoredThumbOwnedBy(
    String deviceId,
  ) async {
    final rows =
        await (_db.select(_db.media)..where(
              (t) =>
                  t.fileType.equals('document') &
                  t.remoteThumbUploadedAt.isNotNull() &
                  (t.originDeviceId.isNull() |
                      t.originDeviceId.equals(deviceId)),
            ))
            .get();
    return withOwners(_db, [
      for (final row in rows) mediaItemFromRow(row, null),
    ]);
  }

  /// Gallery rows that record no origin device, with the asset id each was
  /// linked under: the rows the gallery origin backfill checks against this
  /// device's library (media sync program spec 6.1).
  Future<List<({String id, String platformAssetId})>>
  getGalleryMediaWithoutOrigin() async {
    final rows =
        await (_db.select(_db.media)..where(
              (t) =>
                  t.sourceType.equals(MediaSourceType.platformGallery.name) &
                  t.originDeviceId.isNull() &
                  t.platformAssetId.isNotNull() &
                  t.platformAssetId.equals('').not(),
            ))
            .get();
    return [
      for (final r in rows) (id: r.id, platformAssetId: r.platformAssetId!),
    ];
  }

  /// Records [deviceId] as the origin of each [probed] row that is still
  /// exactly what was probed: a gallery row, under the same asset id, with
  /// no origin yet. Marks each row it stamps pending so peers learn it.
  /// Returns how many it stamped.
  ///
  /// The origin belongs to no fact group, so this bumps the row clock and
  /// republishes the whole row; the gallery origin backfill runs it only
  /// right after a sync for that reason. The rows are probed before this
  /// runs, and the probe loop can be long: the null guard keeps an origin a
  /// sync delivered meanwhile, and the source and asset guards skip a row
  /// the user converted or relinked meanwhile, which the probe no longer
  /// speaks for.
  Future<int> stampOriginDevice(
    List<({String id, String platformAssetId})> probed,
    String deviceId,
  ) async {
    if (probed.isEmpty) return 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    var stamped = 0;
    await _db.transaction(() async {
      for (final row in probed) {
        final id = row.id;
        final written =
            await (_db.update(_db.media)..where(
                  (t) =>
                      t.id.equals(id) &
                      t.originDeviceId.isNull() &
                      t.sourceType.equals(
                        MediaSourceType.platformGallery.name,
                      ) &
                      t.platformAssetId.equals(row.platformAssetId),
                ))
                .write(
                  MediaCompanion(
                    originDeviceId: Value(deviceId),
                    updatedAt: Value(now),
                  ),
                );
        if (written == 0) continue;
        stamped++;
        await _syncRepository.markRecordPending(
          entityType: 'media',
          recordId: id,
          localUpdatedAt: now,
        );
      }
    });
    if (stamped > 0) SyncEventBus.notifyLocalChange();
    return stamped;
  }

  /// This device's own gallery rows with no cloud id yet (null, or empty
  /// after a relink that found none), with the asset id each was linked
  /// under: the rows the gallery cloud id backfill looks up (spec 6.2).
  Future<List<({String id, String platformAssetId})>>
  getOwnGalleryMediaWithoutCloudId(String deviceId) async {
    final rows =
        await (_db.select(_db.media)..where(
              (t) =>
                  t.sourceType.equals(MediaSourceType.platformGallery.name) &
                  t.originDeviceId.equals(deviceId) &
                  t.platformAssetId.isNotNull() &
                  t.platformAssetId.equals('').not() &
                  (t.cloudAssetId.isNull() | t.cloudAssetId.equals('')),
            ))
            .get();
    return [
      for (final r in rows) (id: r.id, platformAssetId: r.platformAssetId!),
    ];
  }

  /// Records each of [found]'s cloud id on its row, if the row is still
  /// exactly what was looked up: a gallery row, under the same asset id,
  /// with no cloud id yet. Marks each row it stamps pending. Returns the
  /// ids it stamped.
  ///
  /// The cloud id belongs to no fact group, so this bumps the row clock and
  /// republishes the whole row, which is why the backfill runs only right
  /// after a sync (as [stampOriginDevice] does). The guards keep a cloud id
  /// a sync delivered meanwhile, and skip a row relinked meanwhile.
  Future<List<String>> stampCloudAssetIds(
    List<({String id, String platformAssetId, String cloudAssetId})> found,
  ) => ChangeLogScope.automatic(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.galleryBackfill,
    body: () => _stampCloudAssetIdsInner(found),
  );

  Future<List<String>> _stampCloudAssetIdsInner(
    List<({String id, String platformAssetId, String cloudAssetId})> found,
  ) async {
    if (found.isEmpty) return const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    final stamped = <String>[];
    await _db.transaction(() async {
      for (final row in found) {
        final written =
            await (_db.update(_db.media)..where(
                  (t) =>
                      t.id.equals(row.id) &
                      t.sourceType.equals(
                        MediaSourceType.platformGallery.name,
                      ) &
                      t.platformAssetId.equals(row.platformAssetId) &
                      (t.cloudAssetId.isNull() | t.cloudAssetId.equals('')),
                ))
                .write(
                  MediaCompanion(
                    cloudAssetId: Value(row.cloudAssetId),
                    updatedAt: Value(now),
                  ),
                );
        if (written == 0) continue;
        stamped.add(row.id);
        await _syncRepository.markRecordPending(
          entityType: 'media',
          recordId: row.id,
          localUpdatedAt: now,
        );
      }
    });
    if (stamped.isNotEmpty) SyncEventBus.notifyLocalChange();
    return stamped;
  }

  /// Marks [ids] pending for sync without changing a column, so the next
  /// changeset carries the rows' facts exactly as they are. Returns how many.
  ///
  /// Stamps fact clocks, never the row clock: the point is to re-send facts,
  /// and a row-clock bump would also make this device's copy of every user
  /// field win on peers (spec 5.1).
  ///
  /// [groups] defaults to the upload group alone, because a caller repairing
  /// lost upload stamps has nothing to say about verification. Handing a
  /// stale `isOrphaned` or `lastVerifiedAt` a brand-new clock would beat a
  /// peer's newer observation of the same file. A caller that really means
  /// to re-send verification facts asks for the group by name.
  ///
  /// One transaction: markFactsPending's own per-row transaction nests as a
  /// savepoint, so a library with thousands of stamped rows commits once.
  Future<int> republishForSync(
    Iterable<String> ids, {
    List<SyncFactGroup> groups = const [SyncFactGroups.mediaUpload],
  }) async {
    final list = ids.toList();
    if (list.isEmpty || groups.isEmpty) return 0;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        for (final id in list) {
          // Re-sends the facts without claiming a user edit: moving the
          // row clock would let this device's copy of every user field
          // win on peers (media sync program spec 5.1).
          for (final group in groups) {
            await _syncRepository.markFactsPending(
              entityType: 'media',
              recordId: id,
              localUpdatedAt: now,
              group: group,
            );
          }
        }
      });
      SyncEventBus.notifyLocalChange();
      _log.info('Republished ${list.length} media rows for sync');
      return list.length;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to republish ${list.length} media rows',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Points every row that references the local file at [from] to [to]
  /// instead, in `file_path` and, where it mirrors the same path, in
  /// `local_path`.
  ///
  /// The row half of a file move (the scanned-logs folder migration, issue
  /// #1645). Rows are marked pending like any other edit: a peer that later
  /// touches the row would otherwise sync the stale path back over this one.
  ///
  /// Returns the number of rows rewritten. Zero is not an error: a file with
  /// no row behind it is simply moved.
  Future<int> relocateLocalFile({
    required String from,
    required String to,
  }) async {
    try {
      final rows =
          await (_db.select(_db.media)..where(
                (t) => t.filePath.equals(from) | t.localPath.equals(from),
              ))
              .get();
      if (rows.isEmpty) return 0;

      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        for (final row in rows) {
          await (_db.update(
            _db.media,
          )..where((t) => t.id.equals(row.id))).write(
            MediaCompanion(
              filePath: Value(row.filePath == from ? to : row.filePath),
              localPath: Value(row.localPath == from ? to : row.localPath),
              updatedAt: Value(now),
            ),
          );
          await _syncRepository.markRecordPending(
            entityType: 'media',
            recordId: row.id,
            localUpdatedAt: now,
          );
        }
      });
      SyncEventBus.notifyLocalChange();
      _log.info('Relocated ${rows.length} media rows: "$from" is now "$to"');
      return rows.length;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to relocate media rows from "$from"',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get all orphaned media
  /// Includes enrichment data (depth, temperature) if available
  Future<List<domain.MediaItem>> getOrphanedMedia() async {
    try {
      final query = _db.select(_db.media).join([
        leftOuterJoin(_db.mediaEnrichment, enrichmentJoinOn(_db)),
      ])..where(_db.media.isOrphaned.equals(true));

      final rows = await query.get();
      return await withOwners(_db, [
        for (final row in rows)
          mediaItemFromRow(
            row.readTable(_db.media),
            row.readTableOrNull(_db.mediaEnrichment),
          ),
      ]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get orphaned media',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Delete all orphaned media, return count
  Future<int> deleteOrphanedMedia() async {
    try {
      _log.info('Deleting all orphaned media');

      // Use transaction to ensure atomicity between query, sync logging, and delete
      return await _db.transaction(() async {
        // Get orphaned media IDs first for sync tracking
        final orphanedQuery = _db.select(_db.media)
          ..where((t) => t.isOrphaned.equals(true));
        final orphaned = await orphanedQuery.get();

        // People tags (issue #1745) would otherwise go by the cascade with
        // no tombstone, and a peer would keep them.
        await _people.deleteForMedia([for (final item in orphaned) item.id]);
        // Gear links (issue #5046) likewise.
        await _gear.deleteForMedia([for (final item in orphaned) item.id]);

        // Delete and log each deletion
        for (final item in orphaned) {
          await _syncRepository.logDeletion(
            entityType: 'media',
            recordId: item.id,
          );
        }

        final deletedCount = await (_db.delete(
          _db.media,
        )..where((t) => t.isOrphaned.equals(true))).go();

        if (deletedCount > 0) {
          SyncEventBus.notifyLocalChange();
        }

        _log.info('Deleted $deletedCount orphaned media items');
        return deletedCount;
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete orphaned media',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get enrichment data for media
  Future<domain.MediaEnrichment?> getEnrichmentForMedia(String mediaId) async {
    try {
      // Newest first, one row: media_id is not unique, and two devices that
      // each enrich a synced photo before seeing the other's row leave two
      // (both survive sync, which applies by id). getSingleOrNull would
      // then throw for that photo on every read.
      final query = _db.select(_db.mediaEnrichment)
        ..where((t) => t.mediaId.equals(mediaId))
        ..orderBy([
          (t) => OrderingTerm.desc(t.createdAt),
          // A tie goes the way the media reads break it.
          (t) => OrderingTerm.desc(t.id),
        ])
        ..limit(1);

      final row = await query.getSingleOrNull();
      return row != null ? mediaEnrichmentFromRow(row) : null;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get enrichment for media: $mediaId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Save enrichment data (insert or update)
  Future<void> saveEnrichment(domain.MediaEnrichment enrichment) async {
    try {
      _log.info('Saving enrichment for media: ${enrichment.mediaId}');
      // One transaction, so its look-up and insert cannot interleave with
      // another save of the same photo, which left two rows (issue #5787).
      await _db.transaction(() => _writeEnrichmentRow(enrichment));
      SyncEventBus.notifyLocalChange();
      _log.info('Saved enrichment for media: ${enrichment.mediaId}');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save enrichment for media: ${enrichment.mediaId}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Saves a batch of enrichments in one transaction.
  ///
  /// One transaction means one commit, all-or-nothing persistence, and ONE
  /// mediaEnrichment table tick, where per-row [saveEnrichment] calls each
  /// tick separately. `watchMediaChanges` trailing-debounces at 300ms, so a
  /// fast per-row burst already coalesced -- but a burst SLOWER than the
  /// window (the dive-media backfill runs from the open media viewer and
  /// can write a row per photo of a dive) re-ran every subscribed provider
  /// (the library re-query included) once per quiet gap. An empty batch
  /// returns without touching the database, so the common "everything
  /// already enriched" pass costs no tick at all.
  Future<void> saveEnrichments(List<domain.MediaEnrichment> enrichments) async {
    if (enrichments.isEmpty) return;
    try {
      _log.info('Saving ${enrichments.length} enrichments');
      // markRecordPending opens its own transaction; Drift nests it as a
      // savepoint because both repositories share the one database instance.
      await _db.transaction(() async {
        for (final enrichment in enrichments) {
          await _writeEnrichmentRow(enrichment);
        }
      });
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save enrichment batch of ${enrichments.length}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Upserts one enrichment row and marks it pending for sync.
  ///
  /// Shared by [saveEnrichment] (single write, then notify) and
  /// [saveEnrichments] (many writes in one transaction, then one notify);
  /// deliberately does NOT call [SyncEventBus.notifyLocalChange] so the
  /// batch path can notify once.
  Future<void> _writeEnrichmentRow(domain.MediaEnrichment enrichment) async {
    final now = DateTime.now();
    final id = enrichment.id.isEmpty ? _uuid.v4() : enrichment.id;

    // The row reads show for this dive. Else a row of a dive the photo has
    // left, re-pointed here; a row of another dive it is still on stays
    // that dive's (issue #5787). media_id is not unique: a photo synced
    // from two devices may have two rows for one dive.
    final rows =
        await (_db.select(_db.mediaEnrichment)
              ..where((t) => t.mediaId.equals(enrichment.mediaId))
              ..orderBy([
                (t) => OrderingTerm.desc(t.createdAt),
                (t) => OrderingTerm.desc(t.id),
              ]))
            .get();
    final linkedDives = rows.isEmpty
        ? const <String>{}
        : (await MediaOwnerLinkRepository().ownersOf(
            enrichment.mediaId,
          )).idsOf(MediaOwnerKind.dive).toSet();
    final existing =
        rows.where((r) => r.diveId == enrichment.diveId).firstOrNull ??
        rows.where((r) => !linkedDives.contains(r.diveId)).firstOrNull;

    if (existing != null) {
      // Update existing enrichment
      await (_db.update(
        _db.mediaEnrichment,
      )..where((t) => t.id.equals(existing.id))).write(
        MediaEnrichmentCompanion(
          // The dive is part of the value, not just a back-pointer: an
          // enrichment is the join product of this media and ONE dive's
          // profile. Leaving it behind would let a row repaired against a
          // different dive keep claiming the old one.
          diveId: Value(enrichment.diveId),
          depthMeters: Value(enrichment.depthMeters),
          temperatureCelsius: Value(enrichment.temperatureCelsius),
          elapsedSeconds: Value(enrichment.elapsedSeconds),
          matchConfidence: Value(enrichment.matchConfidence.name),
          timestampOffsetSeconds: Value(enrichment.timestampOffsetSeconds),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'mediaEnrichment',
        recordId: existing.id,
        localUpdatedAt: now.millisecondsSinceEpoch,
      );
    } else {
      // Insert new enrichment
      await _db
          .into(_db.mediaEnrichment)
          .insert(
            MediaEnrichmentCompanion(
              id: Value(id),
              mediaId: Value(enrichment.mediaId),
              diveId: Value(enrichment.diveId),
              depthMeters: Value(enrichment.depthMeters),
              temperatureCelsius: Value(enrichment.temperatureCelsius),
              elapsedSeconds: Value(enrichment.elapsedSeconds),
              matchConfidence: Value(enrichment.matchConfidence.name),
              timestampOffsetSeconds: Value(enrichment.timestampOffsetSeconds),
              createdAt: Value(now.millisecondsSinceEpoch),
            ),
          );
      await _syncRepository.markRecordPending(
        entityType: 'mediaEnrichment',
        recordId: id,
        localUpdatedAt: now.millisecondsSinceEpoch,
      );
    }
  }

  /// Get count of media for dive
  Future<int> getMediaCountForDive(String diveId) async {
    try {
      final result = await _db
          .customSelect(
            '''
        SELECT COUNT(*) as count
        FROM media_owner_links
        WHERE dive_id = ?
        ''',
            variables: [Variable.withString(diveId)],
          )
          .getSingle();

      return result.data['count'] as int? ?? 0;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get media count for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Gallery rows linked to [diveId], carrying only what gallery dedupe
  /// reads (see [galleryLinkFromRow]): no image data, no enrichment. With
  /// them the rows a connector holds, which name no gallery asset: a gallery
  /// scan would otherwise add their photos again (issue #6293).
  Future<List<domain.MediaItem>> getGalleryLinksForDive(String diveId) =>
      _getGalleryLinks(_ownedBy(MediaOwnerKind.dive, diveId), 'dive: $diveId');

  /// Site counterpart of [getGalleryLinksForDive].
  Future<List<domain.MediaItem>> getGalleryLinksForSite(String siteId) =>
      _getGalleryLinks(_ownedBy(MediaOwnerKind.site, siteId), 'site: $siteId');

  /// Gallery links of the rows kept with no dive, site or gear (issue
  /// #5122), for skipping picks already kept that way. A stray unlinked row
  /// (one the sweep has not reached) is not a keep, so it does not count.
  Future<List<domain.MediaItem>> getGalleryLinksUnplaced() => _getGalleryLinks(
    isLinkedToLogbook(_db.media).not() & _db.media.retainInLibrary.equals(true),
    'no place',
  );

  Future<List<domain.MediaItem>> _getGalleryLinks(
    Expression<bool> scope,
    String scopeLabel,
  ) async {
    try {
      final m = _db.media;
      final query = _db.selectOnly(m)
        ..addColumns(galleryLinkColumns(m))
        ..where(
          scope &
              (m.platformAssetId.isNotNull() |
                  m.sourceType.equals(MediaSourceType.serviceConnector.name)),
        );
      final rows = await query.get();
      return await withOwners(_db, [
        for (final row in rows) galleryLinkFromRow(row, m),
      ]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get gallery links for $scopeLabel',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get the set of local file paths already linked to a specific dive.
  ///
  /// The desktop dedupe key: Windows / Linux imports are `localFile` rows
  /// with a null `platform_asset_id`, so gallery dedupe (see
  /// `LinkedGalleryAssets`) cannot see them and duplicate detection has to
  /// key on the path instead. The path is also the more stable key -- the
  /// desktop picker's synthetic asset id embeds the file's mtime, so it
  /// changes whenever the file is touched.
  Future<Set<String>> getLinkedLocalPathsForDive(String diveId) async {
    try {
      final result = await _db
          .customSelect(
            'SELECT local_path FROM media '
            'WHERE ${MediaOwnerLinkRepository.ownedBySql(MediaOwnerKind.dive)} '
            'AND local_path IS NOT NULL',
            variables: [Variable.withString(diveId)],
          )
          .get();
      return result.map((row) => row.data['local_path'] as String).toSet();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get linked local paths for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Site counterpart of [getLinkedLocalPathsForDive]: file-import dedupe
  /// for direct site attachments.
  Future<Set<String>> getLinkedLocalPathsForSite(String siteId) async {
    try {
      final result = await _db
          .customSelect(
            'SELECT local_path FROM media '
            'WHERE ${MediaOwnerLinkRepository.ownedBySql(MediaOwnerKind.site)} '
            'AND local_path IS NOT NULL',
            variables: [Variable.withString(siteId)],
          )
          .get();
      return result.map((row) => row.data['local_path'] as String).toSet();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get linked local paths for site: $siteId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Equipment counterpart of [getLinkedLocalPathsForDive]: file-import
  /// dedupe for pictures and documents attached to gear (issue #5944).
  Future<Set<String>> getLinkedLocalPathsForEquipment(
    String equipmentId,
  ) async {
    try {
      final result = await _db
          .customSelect(
            'SELECT local_path FROM media '
            'WHERE ${MediaOwnerLinkRepository.ownedBySql(MediaOwnerKind.equipment)} '
            'AND local_path IS NOT NULL',
            variables: [Variable.withString(equipmentId)],
          )
          .get();
      return result.map((row) => row.data['local_path'] as String).toSet();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get linked local paths for equipment: $equipmentId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Local paths of the rows kept with no dive, site, gear (issue #5122) or
  /// trip (issue #1746).
  Future<Set<String>> getLinkedLocalPathsUnplaced() async {
    try {
      final result = await _db
          .customSelect(
            'SELECT local_path FROM media '
            'WHERE NOT ${MediaOwnerLinkRepository.hasAnyOwnerSql()} '
            'AND retain_in_library = 1 '
            'AND local_path IS NOT NULL',
          )
          .get();
      return result.map((row) => row.data['local_path'] as String).toSet();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get linked local paths for media with no place',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The oldest live row kept with no place (`retain_in_library`, no owner)
  /// that is the same picture as [platformAssetId] or [localPath], or null
  /// (issue #5771). With neither identity there is nothing to match.
  Future<String?> findUnplacedMatch({
    String? platformAssetId,
    String? localPath,
  }) async {
    final identities = <(String, String)>[
      if (platformAssetId?.trim() case final v? when v.isNotEmpty)
        ('platform_asset_id', v),
      if (localPath?.trim() case final v? when v.isNotEmpty) ('local_path', v),
    ];
    if (identities.isEmpty) return null;
    final same = identities.map((i) => '${i.$1} = ?').join(' OR ');
    final row = await _db
        .customSelect(
          'SELECT id FROM media '
          'WHERE ($same) '
          'AND retain_in_library = 1 '
          'AND NOT ${MediaOwnerLinkRepository.hasAnyOwnerSql()} '
          'ORDER BY created_at, id LIMIT 1',
          variables: [for (final i in identities) Variable.withString(i.$2)],
        )
        .getSingleOrNull();
    return row?.read<String>('id');
  }

  /// Get GPS coordinates from media attached to a dive.
  ///
  /// Returns a list of (latitude, longitude, takenAt) tuples from photos
  /// that have valid GPS coordinates. Useful for suggesting dive site location
  /// when photos have GPS but the dive doesn't have a site.
  Future<List<({double latitude, double longitude, DateTime takenAt})>>
  getGpsFromDiveMedia(String diveId) async {
    try {
      final result = await _db
          .customSelect(
            '''
        SELECT latitude, longitude, taken_at
        FROM media
        WHERE ${MediaOwnerLinkRepository.ownedBySql(MediaOwnerKind.dive)}
        AND latitude IS NOT NULL
        AND longitude IS NOT NULL
        AND NOT (latitude = 0 AND longitude = 0)
        ORDER BY taken_at ASC
        ''',
            variables: [Variable.withString(diveId)],
          )
          .get();

      return result
          .map(
            (row) => (
              latitude: row.data['latitude'] as double,
              longitude: row.data['longitude'] as double,
              takenAt: DateTime.fromMillisecondsSinceEpoch(
                row.data['taken_at'] as int,
                isUtc: true,
              ),
            ),
          )
          .toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get GPS from dive media: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The best photo fix for each of [diveIds]: the GPS-tagged media row whose
  /// capture time is nearest the dive's entry time (see
  /// [selectBestPhotoGps]). One join query, no dive hydration. Dives with no
  /// usable fix are absent from the map.
  Future<Map<String, PhotoGpsPoint>> getBestPhotoGpsForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return const {};
    try {
      final samplesByDive = <String, List<PhotoGpsPoint>>{};
      final entryByDive = <String, DateTime>{};
      // SQLite caps bound variables; chunk generously below the limit.
      for (var i = 0; i < diveIds.length; i += 500) {
        final chunk = diveIds.sublist(
          i,
          i + 500 > diveIds.length ? diveIds.length : i + 500,
        );
        final m = _db.media;
        final l = _db.mediaOwnerLinks;
        final d = _db.dives;
        // Through the owner links: a photo on two dives is a sample of each.
        final query =
            _db.select(m).join([
              innerJoin(l, l.mediaId.equalsExp(m.id)),
              innerJoin(d, d.id.equalsExp(l.diveId)),
            ])..where(
              l.diveId.isIn(chunk) &
                  m.latitude.isNotNull() &
                  m.longitude.isNotNull() &
                  m.takenAt.isNotNull() &
                  (m.latitude.equals(0) & m.longitude.equals(0)).not(),
            );
        for (final row in await query.get()) {
          final media = row.readTable(m);
          final dive = row.readTable(d);
          final diveId = row.readTable(l).diveId!;
          entryByDive[diveId] = DateTime.fromMillisecondsSinceEpoch(
            dive.entryTime ?? dive.diveDateTime,
            isUtc: true,
          );
          samplesByDive.putIfAbsent(diveId, () => []).add((
            mediaId: media.id,
            location: GeoPoint(media.latitude!, media.longitude!),
            takenAt: DateTime.fromMillisecondsSinceEpoch(
              media.takenAt!,
              isUtc: true,
            ),
          ));
        }
      }
      return {
        for (final e in samplesByDive.entries)
          e.key: ?selectBestPhotoGps(e.value, entryByDive[e.key]!),
      };
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get best photo GPS for dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The best photo fix for one dive, or null. See [getBestPhotoGpsForDives].
  Future<({double latitude, double longitude})?> getBestGpsFromDiveMedia(
    String diveId,
  ) async {
    final best = (await getBestPhotoGpsForDives([diveId]))[diveId];
    if (best == null) return null;
    return (
      latitude: best.location.latitude,
      longitude: best.location.longitude,
    );
  }

  /// Get pending suggestion count for dive
  Future<int> getPendingSuggestionCount(String diveId) async {
    try {
      final result = await _db
          .customSelect(
            '''
        SELECT COUNT(*) as count
        FROM pending_photo_suggestions
        WHERE dive_id = ?
        AND dismissed = 0
        ''',
            variables: [Variable.withString(diveId)],
          )
          .getSingle();

      return result.data['count'] as int? ?? 0;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get pending suggestion count for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Remote asset ids of every connector-sourced media row. Media rows sync
  /// via HLC, so this covers rows created on other devices too: it is the
  /// scan-time dedup set that keeps a second connected device from
  /// re-creating the same Lightroom links.
  Future<Set<String>> getConnectorRemoteAssetIds() async {
    final remoteAssetId = _db.media.remoteAssetId;
    final query = _db.selectOnly(_db.media)
      ..addColumns([remoteAssetId])
      ..where(
        _db.media.sourceType.equals(MediaSourceType.serviceConnector.name) &
            remoteAssetId.isNotNull(),
      );
    final rows = await query.get();
    return rows.map((r) => r.read(remoteAssetId)!).toSet();
  }

  /// Remote asset ids held by live (non-dismissed) pending suggestions.
  Future<Set<String>> getPendingSuggestionRemoteAssetIds() async {
    final remoteAssetId = _db.pendingPhotoSuggestions.remoteAssetId;
    final query = _db.selectOnly(_db.pendingPhotoSuggestions)
      ..addColumns([remoteAssetId])
      ..where(
        _db.pendingPhotoSuggestions.dismissed.equals(false) &
            remoteAssetId.isNotNull(),
      );
    final rows = await query.get();
    return rows.map((r) => r.read(remoteAssetId)!).toSet();
  }

  /// Inserts a pending suggestion; fills the id with a uuid when empty.
  /// Per-device table: no sync record, no HLC.
  Future<domain.PendingPhotoSuggestion> createPendingSuggestion(
    domain.PendingPhotoSuggestion suggestion,
  ) async {
    final id = suggestion.id.isEmpty ? _uuid.v4() : suggestion.id;
    await _db
        .into(_db.pendingPhotoSuggestions)
        .insert(
          PendingPhotoSuggestionsCompanion.insert(
            id: id,
            diveId: suggestion.diveId,
            platformAssetId: suggestion.platformAssetId,
            takenAt: suggestion.takenAt.millisecondsSinceEpoch,
            thumbnailPath: Value(suggestion.thumbnailPath),
            dismissed: Value(suggestion.dismissed),
            createdAt: suggestion.createdAt.millisecondsSinceEpoch,
            connectorAccountId: Value(suggestion.connectorAccountId),
            remoteAssetId: Value(suggestion.remoteAssetId),
          ),
        );
    return domain.PendingPhotoSuggestion(
      id: id,
      diveId: suggestion.diveId,
      platformAssetId: suggestion.platformAssetId,
      takenAt: suggestion.takenAt,
      thumbnailPath: suggestion.thumbnailPath,
      dismissed: suggestion.dismissed,
      createdAt: suggestion.createdAt,
      connectorAccountId: suggestion.connectorAccountId,
      remoteAssetId: suggestion.remoteAssetId,
    );
  }

  /// Live (non-dismissed) suggestions for a dive, oldest capture first.
  Future<List<domain.PendingPhotoSuggestion>> getPendingSuggestionsForDive(
    String diveId,
  ) async {
    final query = _db.select(_db.pendingPhotoSuggestions)
      ..where((t) => t.diveId.equals(diveId) & t.dismissed.equals(false))
      ..orderBy([(t) => OrderingTerm.asc(t.takenAt)]);
    final rows = await query.get();
    return rows.map(_mapRowToSuggestion).toList();
  }

  Future<void> dismissPendingSuggestion(String id) async {
    await (_db.update(_db.pendingPhotoSuggestions)
          ..where((t) => t.id.equals(id)))
        .write(const PendingPhotoSuggestionsCompanion(dismissed: Value(true)));
  }

  /// Removes every candidate row for a confirmed connector asset (an
  /// ambiguous match creates one suggestion per candidate dive).
  Future<void> deleteSuggestionsForRemoteAsset(String remoteAssetId) async {
    await (_db.delete(
      _db.pendingPhotoSuggestions,
    )..where((t) => t.remoteAssetId.equals(remoteAssetId))).go();
  }

  domain.PendingPhotoSuggestion _mapRowToSuggestion(
    PendingPhotoSuggestion row,
  ) {
    return domain.PendingPhotoSuggestion(
      id: row.id,
      diveId: row.diveId,
      platformAssetId: row.platformAssetId,
      takenAt: DateTime.fromMillisecondsSinceEpoch(row.takenAt, isUtc: true),
      thumbnailPath: row.thumbnailPath,
      dismissed: row.dismissed,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row.createdAt,
        isUtc: true,
      ),
      connectorAccountId: row.connectorAccountId,
      remoteAssetId: row.remoteAssetId,
    );
  }

  /// Stamps the content identity computed by the upload pipeline. A synced
  /// row update: peers learn the hash even before upload confirmation.
  Future<void> stampContentIdentity(
    String mediaId, {
    required String contentHash,
    required int sizeBytes,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // One transaction: a fact column and the clock that orders it must not
    // be able to come apart. Written separately, a crash between them left
    // the new value under the PREVIOUS group clock and with no pending
    // record, so a later row edit exported it under that stale clock and a
    // peer's older fact beat it (media sync program spec 5.1).
    await _db.transaction(() async {
      await (_db.update(_db.media)..where((t) => t.id.equals(mediaId))).write(
        MediaCompanion(
          contentHash: Value(contentHash),
          contentSizeBytes: Value(sizeBytes),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markFactsPending(
        entityType: 'media',
        recordId: mediaId,
        localUpdatedAt: now,
        group: SyncFactGroups.mediaUpload,
      );
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Confirms the original object exists in the media store. Once this
  /// syncs, every device knows the bytes are fetchable.
  ///
  /// Returns whether it was written: false, with nothing written, when
  /// another store holds the row's stamps and [takesOver], asked inside
  /// the transaction, answers false.
  Future<bool> stampRemoteUploaded(
    String mediaId, {
    required DateTime uploadedAt,
    String? storeId,
    Future<bool> Function()? takesOver,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // One transaction: a fact column and the clock that orders it must not
    // be able to come apart. Written separately, a crash between them left
    // the new value under the PREVIOUS group clock and with no pending
    // record, so a later row edit exported it under that stale clock and a
    // peer's older fact beat it (media sync program spec 5.1).
    final applied = await _db.transaction(() async {
      final base = await _storeColumns(mediaId, storeId, takesOver: takesOver);
      if (base == null) return false;
      await (_db.update(_db.media)..where((t) => t.id.equals(mediaId))).write(
        base.copyWith(
          remoteUploadedAt: Value(uploadedAt.millisecondsSinceEpoch),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markFactsPending(
        entityType: 'media',
        recordId: mediaId,
        localUpdatedAt: now,
        group: SyncFactGroups.mediaUpload,
      );
      return true;
    });
    if (applied) SyncEventBus.notifyLocalChange();
    return applied;
  }

  /// A media row is linked to the logbook when it has an owner link: a
  /// dive, site, trip, piece of gear or dive center (orphan-prevention spec
  /// section 3, issue #5272). Single definition shared by the deletion
  /// cascades, the unlink partitions, and the orphan backlog sweep so the
  /// predicates cannot drift apart.
  static Expression<bool> isLinkedToLogbook($MediaTable m) =>
      CustomExpression<bool>(
        'EXISTS (SELECT 1 FROM media_owner_links ol '
        'WHERE ol.media_id = "${m.aliasedName}".id)',
      );

  /// Whether the row is the cover a diver chose for a species (issue
  /// #5771). A cover may be kept with no place, and is still uploaded so it
  /// reaches the diver's other devices; a cleared cover names no media.
  ///
  /// A live cover only, as the gallery shows one: the photo still carries
  /// the species' tag. A cover whose tag was removed stands for nothing and
  /// is not uploaded.
  ///
  /// Not correlated: species_covers has no index on media_id, and SQLite
  /// builds this set once rather than scanning the covers per media row.
  static Expression<bool> isSpeciesCover($MediaTable m) =>
      CustomExpression<bool>(
        '"${m.aliasedName}".id IN (SELECT sc.media_id FROM species_covers sc '
        'JOIN media_species ms ON ms.media_id = sc.media_id '
        'AND ms.species_id = sc.species_id '
        'WHERE sc.media_id IS NOT NULL)',
      );

  /// Splits the media of dying owners of [kind] (orphan-prevention spec
  /// 4.2, issue #5272): `doomed` rows belong to nothing else and die with
  /// them (full items because the blob-delete intent needs
  /// contentHash/filename/type); `unlinkIds` survive on another record, or
  /// kept in the library, and only lose their links to the dying owners.
  Future<({List<domain.MediaItem> doomed, List<String> unlinkIds})>
  partitionForOwnerDeletion(MediaOwnerKind kind, List<String> ownerIds) async {
    // Not a correctness guard: bulk callers legitimately hand over empty
    // collections, and there is no reason to make the database prove that
    // nothing matches.
    if (ownerIds.isEmpty) {
      return (doomed: const <domain.MediaItem>[], unlinkIds: const <String>[]);
    }
    final dying = ownerIds.toSet();
    // Chunked: a bulk delete can pass more owners than SQLite binds in one
    // statement (issue #1953). Deduplicated first, or a photo on two dying
    // owners would be doomed twice.
    final mediaIds = <String>{
      for (final chunk in seriesIdChunks(dying.toList()))
        for (final row
            in await (_db.selectOnly(_db.mediaOwnerLinks)
                  ..addColumns([_db.mediaOwnerLinks.mediaId])
                  ..where(
                    MediaOwnerLinkRepository.linkColumn(
                      _db.mediaOwnerLinks,
                      kind,
                    ).isIn(chunk),
                  ))
                .get())
          row.read(_db.mediaOwnerLinks.mediaId)!,
    };
    final owners = await _owners.ownersOfMany(mediaIds);
    final doomed = <domain.MediaItem>[];
    final unlinkIds = <String>[];
    for (final chunk in seriesIdChunks(mediaIds.toList())) {
      for (final row in await (_db.select(
        _db.media,
      )..where((t) => t.id.isIn(chunk))).get()) {
        final rowOwners = owners[row.id] ?? MediaOwners.none;
        // Any surviving link keeps the row: a photo the site gallery still
        // shows, or an invoice still filed against another piece of gear.
        final keep =
            row.retainInLibrary ||
            rowOwners.refs.any((r) => r.kind != kind || !dying.contains(r.id));
        if (keep) {
          unlinkIds.add(row.id);
        } else {
          doomed.add(mediaItemFromRow(row, null, rowOwners));
        }
      }
    }
    return (doomed: doomed, unlinkIds: unlinkIds);
  }

  /// Removes the links of [mediaIds] to the dying owners [ownerIds] of
  /// [kind], tombstoned, so the unlink propagates to other devices instead
  /// of a silent cascade diverging them. Keyed on the owners, so a row
  /// relinked elsewhere since the partition keeps that new link.
  Future<void> _unlinkFromDeletedOwners(
    MediaOwnerKind kind,
    List<String> mediaIds,
    List<String> ownerIds,
  ) async {
    if (mediaIds.isEmpty || ownerIds.isEmpty) return;
    await _db.transaction(() async {
      for (final mediaId in mediaIds.toSet()) {
        for (final ownerId in ownerIds.toSet()) {
          await _owners.unlink(
            mediaId,
            MediaOwnerRef(kind, ownerId),
            notify: false,
          );
        }
      }
    });
    _db.notifyUpdates({TableUpdate.onTable(_db.media)});
    SyncEventBus.notifyLocalChange();
  }

  /// [partitionForOwnerDeletion] for dying dives.
  Future<({List<domain.MediaItem> doomed, List<String> unlinkIds})>
  partitionMediaForDiveDeletion(List<String> diveIds) =>
      partitionForOwnerDeletion(MediaOwnerKind.dive, diveIds);

  /// Unlinks surviving media from the deleted dives [diveIds], tombstoned.
  /// The enrichment is dive-scoped (depth and elapsed time on THAT dive's
  /// profile) and would cascade silently with the dive, so it is dropped
  /// here with tombstones, or a peer re-adds it on its next publish (media
  /// sync program spec 5.3).
  Future<void> unlinkMediaFromDeletedDives(
    List<String> mediaIds,
    List<String> diveIds,
  ) async {
    if (mediaIds.isEmpty || diveIds.isEmpty) return;
    await _db.transaction(() async {
      await _dropEnrichmentForDives(mediaIds, diveIds.toSet());
      await _unlinkFromDeletedOwners(MediaOwnerKind.dive, mediaIds, diveIds);
    });
  }

  /// [partitionForOwnerDeletion] for dying sites.
  Future<({List<domain.MediaItem> doomed, List<String> unlinkIds})>
  partitionMediaForSiteDeletion(List<String> siteIds) =>
      partitionForOwnerDeletion(MediaOwnerKind.site, siteIds);

  /// Unlinks surviving media from the deleted sites [siteIds], tombstoned.
  /// Leaves `retain_in_library` as it is: a row the diver kept (issue
  /// #5122) stays out of the orphan sweep with no place.
  Future<void> unlinkMediaFromDeletedSites(
    List<String> mediaIds,
    List<String> siteIds,
  ) => _unlinkFromDeletedOwners(MediaOwnerKind.site, mediaIds, siteIds);

  /// [partitionForOwnerDeletion] for dying gear (issue #1517).
  Future<({List<domain.MediaItem> doomed, List<String> unlinkIds})>
  partitionMediaForEquipmentDeletion(List<String> equipmentIds) =>
      partitionForOwnerDeletion(MediaOwnerKind.equipment, equipmentIds);

  /// Unlinks surviving media from the deleted gear [equipmentIds],
  /// tombstoned. The check-in link goes too (issue #3355): the item's
  /// check-ins go with it, so a surviving row backs up none of them.
  Future<void> unlinkMediaFromDeletedEquipment(
    List<String> mediaIds,
    List<String> equipmentIds,
  ) async {
    await _unlinkFromDeletedOwners(
      MediaOwnerKind.equipment,
      mediaIds,
      equipmentIds,
    );
    await _unlinkColumns(
      mediaIds,
      const MediaCompanion(observationId: Value(null)),
    );
  }

  /// Stage B of the repair apply (Media section Phase 3): commits every
  /// prepared write in one transaction with per-row HLC marking. Stage A
  /// (hashing, bookmarks) happened per row before this; Stage C (queue
  /// enqueues, cloud-backed conversion) follows after.
  Future<void> applyRepairWrites(List<RepairWrite> writes) async {
    if (writes.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    // The origin follows the new address, as at link time: a gallery asset
    // or a file resolves only here, so this device becomes the origin (kept
    // foreign or missing, the device that relinked it could never call it
    // gone, spec 6.1); a shared source records none.
    final origins = {
      for (final type in {for (final w in writes) w.newSourceType})
        type: await _originFor(type),
    };
    await _db.transaction(() async {
      for (final write in writes) {
        final origin = origins[write.newSourceType];
        // sourceType is the resolver dispatch key, so a repair must always
        // restate it: relinking a dead gallery row to a file on disk while
        // leaving sourceType alone would keep routing the row through
        // PlatformGalleryResolver, turning a visibly-missing item into a
        // silently-missing one the moment the orphan flag lifts.
        final toGallery =
            write.newSourceType == MediaSourceType.platformGallery;
        await (_db.update(
          _db.media,
        )..where((t) => t.id.equals(write.mediaId))).write(
          MediaCompanion(
            localPath: toGallery
                ? const Value(null)
                : Value(write.newLocalPath),
            bookmarkRef: write.newBookmarkRef == null && !toGallery
                ? const Value.absent()
                : Value(write.newBookmarkRef),
            // Null for a file repair: the old asset id addresses an asset
            // that no longer exists on this device.
            platformAssetId: Value(write.newPlatformAssetId),
            // A relink to the gallery replaces the cloud id with the new
            // asset's ('' when it has none); any other repair leaves it,
            // since only a gallery row is ever resolved by it.
            cloudAssetId: toGallery
                ? Value(write.newCloudAssetId ?? '')
                : const Value.absent(),
            sourceType: Value(write.newSourceType.name),
            // Written even when null: a shared source records no origin at
            // link time, and the old one described an address this row no
            // longer has.
            originDeviceId: Value(origin),
            isOrphaned: const Value(false),
            lastVerifiedAt: Value(now),
            updatedAt: Value(now),
          ),
        );
        await _syncRepository.markRecordPending(
          entityType: 'media',
          recordId: write.mediaId,
          localUpdatedAt: now,
          // The pointer edit restates the verification facts too.
          alsoStamp: const [SyncFactGroups.mediaVerification],
        );
      }
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Moves local-file row [mediaId] onto photo library asset [assetId], the
  /// row the Gallery tab would have written (issue #5400). For a row whose
  /// file was file_picker's Android cache copy, cleared since, and whose
  /// photo a library search found again. The row keeps its id, so its
  /// caption, tags, enrichment and species findings stay with it; the orphan
  /// flag lifts. A row that no longer points at [fromPath], the picker copy
  /// the search was for, is left alone: relinked meanwhile, or repointed at
  /// another file by the diver or a repair. [fromPath] is matched where the
  /// resolver read it, `localPath`, else `filePath`. Sync-safe like
  /// [convertToCloudBacked]: only the pointer columns are written. Returns
  /// whether the row moved.
  ///
  /// A row whose dive, site, gear or dive center already links [assetId]
  /// is not moved either: the diver added the photo again after the copy
  /// went, and moving the dead row would show it twice.
  Future<bool> relinkToGalleryAsset(
    String mediaId, {
    required String assetId,
    required String fromPath,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final moved = await _db.transaction(() async {
      if (await _ownerAlreadyLinks(mediaId, assetId)) return false;
      final written =
          await (_db.update(_db.media)..where(
                (t) =>
                    t.id.equals(mediaId) &
                    t.sourceType.equals(MediaSourceType.localFile.name) &
                    (t.localPath.equals(fromPath) |
                        (t.localPath.isNull() & t.filePath.equals(fromPath))),
              ))
              .write(
                MediaCompanion(
                  sourceType: Value(MediaSourceType.platformGallery.name),
                  platformAssetId: Value(assetId),
                  localPath: const Value(null),
                  bookmarkRef: const Value(null),
                  filePath: const Value(''),
                  isOrphaned: const Value(false),
                  lastVerifiedAt: Value(now),
                  updatedAt: Value(now),
                ),
              );
      if (written == 0) return false;
      await _syncRepository.markRecordPending(
        entityType: 'media',
        recordId: mediaId,
        localUpdatedAt: now,
        // The pointer edit restates the verification facts too.
        alsoStamp: const [SyncFactGroups.mediaVerification],
      );
      return true;
    });
    if (moved) SyncEventBus.notifyLocalChange();
    return moved;
  }

  /// Whether another row sharing a dive, site, gear item or dive center
  /// with row [mediaId] already links library asset [assetId].
  Future<bool> _ownerAlreadyLinks(String mediaId, String assetId) async {
    final twin = await _db
        .customSelect(
          'SELECT 1 FROM media m2 '
          'JOIN media_owner_links l2 ON l2.media_id = m2.id '
          'JOIN media_owner_links l1 ON l1.media_id = ? AND ('
          'l1.dive_id = l2.dive_id OR l1.site_id = l2.site_id OR '
          'l1.equipment_id = l2.equipment_id OR '
          'l1.dive_center_id = l2.dive_center_id) '
          'WHERE m2.id != ? AND m2.platform_asset_id = ? LIMIT 1',
          variables: [
            Variable.withString(mediaId),
            Variable.withString(mediaId),
            Variable.withString(assetId),
          ],
          readsFrom: {_db.media, _db.mediaOwnerLinks},
        )
        .getSingleOrNull();
    return twin != null;
  }

  /// Converts rows to cloud-backed [MediaSourceType.mediaStore] (Media
  /// section Phase 3): the store becomes the source of truth, the local
  /// pointers clear, and the orphan flag lifts. Refused per row without the
  /// contentHash + remoteUploadedAt stamp pair -- converting an unconfirmed
  /// row would render nothing anywhere. The stamp must also be one made in
  /// [storeId], the attached store, or name no store (issue #3482): a row
  /// whose only copy is in a store the device has changed away from would
  /// resolve against one that never held it. Sync-safe like
  /// [_unlinkColumns]. Returns the ids actually converted.
  Future<Set<String>> convertToCloudBacked(
    List<String> mediaIds, {
    required String storeId,
  }) async {
    if (mediaIds.isEmpty) return const {};
    final rows = await (_db.select(
      _db.media,
    )..where((t) => t.id.isIn(mediaIds))).get();
    final qualified = [
      for (final row in rows)
        if (row.contentHash != null &&
            row.remoteUploadedAt != null &&
            (row.remoteStoreId == null || row.remoteStoreId == storeId))
          row.id,
    ];
    if (qualified.isEmpty) return const {};
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await (_db.update(_db.media)..where((t) => t.id.isIn(qualified))).write(
        MediaCompanion(
          sourceType: Value(MediaSourceType.mediaStore.name),
          localPath: const Value(null),
          bookmarkRef: const Value(null),
          platformAssetId: const Value(null),
          isOrphaned: const Value(false),
          lastVerifiedAt: Value(now),
          updatedAt: Value(now),
        ),
      );
      for (final id in qualified) {
        await _syncRepository.markRecordPending(
          entityType: 'media',
          recordId: id,
          localUpdatedAt: now,
          // The pointer edit restates the verification facts too.
          alsoStamp: const [SyncFactGroups.mediaVerification],
        );
      }
    });
    SyncEventBus.notifyLocalChange();
    return qualified.toSet();
  }

  /// Deletes the enrichment rows of [mediaIds], each with a tombstone.
  ///
  /// An enrichment is the join product of a media item and ONE dive's
  /// profile, so it is stale the moment that dive link changes: both the
  /// move path and the unlink path have to drop it rather than leave the
  /// photo reporting a depth and elapsed time from a dive it has left.
  /// mediaEnrichment is an HLC-synced entity, so the drop needs a logged
  /// deletion rather than a silent disappearance.
  ///
  /// Deletion needs this as much as the link-changing paths do, even though
  /// the FK cascade would remove the child rows on its own: the cascade logs
  /// nothing, so the one operation that destroys the most data would be the
  /// one telling peers the least. A peer's live child of a media row we have
  /// deleted is already skipped on merge (mediaEnrichment's parentRefs are
  /// `nullable: false`), so this is not the only thing standing between us
  /// and a resurrected row; it removes the dependence on that interplay, and
  /// on foreign keys being enabled at all.
  ///
  /// Caller supplies the transaction; this does no committing of its own.
  /// As [_dropEnrichmentRows], but only the rows belonging to [diveIds].
  ///
  /// The dive-deletion path must not touch enrichment a row gained on
  /// ANOTHER dive: the partition that chose these ids ran before this call,
  /// and a row can be relinked in between.
  ///
  /// Chunked over [mediaIds], with each row's dive checked against [diveIds]
  /// here rather than bound beside them (see [unlinkMediaFromDeletedDives]).
  Future<void> _dropEnrichmentForDives(
    List<String> mediaIds,
    Set<String> diveIds,
  ) async {
    final stale = [
      for (final chunk in seriesIdChunks(mediaIds))
        for (final row in await (_db.select(
          _db.mediaEnrichment,
        )..where((t) => t.mediaId.isIn(chunk))).get())
          if (diveIds.contains(row.diveId)) row,
    ];
    for (final row in stale) {
      await (_db.delete(
        _db.mediaEnrichment,
      )..where((t) => t.id.equals(row.id))).go();
      await _syncRepository.logDeletion(
        entityType: 'mediaEnrichment',
        recordId: row.id,
      );
    }
  }

  /// Chunked: the dive-deletion cascade reaches this with every photo on
  /// the dives being deleted (issue #1953).
  Future<void> _dropEnrichmentRows(List<String> mediaIds) async {
    final stale = [
      for (final chunk in seriesIdChunks(mediaIds))
        ...await (_db.select(
          _db.mediaEnrichment,
        )..where((t) => t.mediaId.isIn(chunk))).get(),
    ];
    for (final row in stale) {
      await (_db.delete(
        _db.mediaEnrichment,
      )..where((t) => t.id.equals(row.id))).go();
      await _syncRepository.logDeletion(
        entityType: 'mediaEnrichment',
        recordId: row.id,
      );
    }
  }

  /// Splits [mediaIds] by whether anything other than [owner] still needs
  /// the row, for an unlink from [owner] (issue #5272).
  ///
  /// `keptIds` rows survive with only the link to [owner] removed: an
  /// unlink scoped to one record must never destroy a photo another dive,
  /// site, trip, piece of gear or center still shows as a side effect.
  Future<({List<String> deletable, List<String> keptIds})>
  partitionForOwnerUnlink(List<String> mediaIds, MediaOwnerRef owner) async {
    if (mediaIds.isEmpty) {
      return (deletable: const <String>[], keptIds: const <String>[]);
    }
    final owners = await _owners.ownersOfMany(mediaIds);
    final existing = {
      for (final chunk in seriesIdChunks(mediaIds.toSet().toList()))
        for (final row
            in await (_db.selectOnly(_db.media)
                  ..addColumns([_db.media.id])
                  ..where(_db.media.id.isIn(chunk)))
                .get())
          row.read(_db.media.id)!,
    };
    final deletable = <String>[];
    final keptIds = <String>[];
    for (final id in mediaIds.toSet()) {
      if (!existing.contains(id)) continue;
      final others = (owners[id] ?? MediaOwners.none).removing(owner);
      (others.isNotEmpty ? keptIds : deletable).add(id);
    }
    return (deletable: deletable, keptIds: keptIds);
  }

  /// [partitionForOwnerUnlink] for dive [diveId].
  Future<({List<String> deletable, List<String> keptIds})>
  partitionForDiveUnlink(List<String> mediaIds, String diveId) =>
      partitionForOwnerUnlink(
        mediaIds,
        MediaOwnerRef(MediaOwnerKind.dive, diveId),
      );

  /// [partitionForOwnerUnlink] for site [siteId].
  Future<({List<String> deletable, List<String> keptIds})>
  partitionForSiteUnlink(List<String> mediaIds, String siteId) =>
      partitionForOwnerUnlink(
        mediaIds,
        MediaOwnerRef(MediaOwnerKind.site, siteId),
      );

  /// [partitionForOwnerUnlink] for the gear [equipmentId].
  Future<({List<String> deletable, List<String> keptIds})>
  partitionForEquipmentUnlink(List<String> mediaIds, String equipmentId) =>
      partitionForOwnerUnlink(
        mediaIds,
        MediaOwnerRef(MediaOwnerKind.equipment, equipmentId),
      );

  /// Of [mediaIds], those carrying metadata a user typed or set that no
  /// source file holds: a caption, the favorite flag, a species tag, a
  /// person tagged on it (issue #1745), gear linked to it (issue #5046), or
  /// one of its own tags (issue #5139).
  ///
  /// Used to decide whether an unlink needs to warn before it removes the
  /// rows.
  Future<Set<String>> idsWithUserMetadata(List<String> mediaIds) async {
    if (mediaIds.isEmpty) return {};
    // Chunked: a "select all" in the library can pass thousands of ids,
    // past SQLite's bound-variable limit for a single IN (...).
    const chunkSize = 500;
    final out = <String>{};
    for (var i = 0; i < mediaIds.length; i += chunkSize) {
      final chunk = mediaIds.sublist(
        i,
        i + chunkSize < mediaIds.length ? i + chunkSize : mediaIds.length,
      );
      final rows =
          await (_db.select(_db.media)..where(
                (t) =>
                    t.id.isIn(chunk) &
                    (t.isFavorite.equals(true) |
                        (t.caption.isNotNull() & t.caption.equals('').not())),
              ))
              .get();
      final tagged =
          await (_db.selectOnly(_db.mediaSpecies)
                ..addColumns([_db.mediaSpecies.mediaId])
                ..where(_db.mediaSpecies.mediaId.isIn(chunk)))
              .get();
      final withPeople =
          await (_db.selectOnly(_db.mediaPeople)
                ..addColumns([_db.mediaPeople.mediaId])
                ..where(_db.mediaPeople.mediaId.isIn(chunk)))
              .get();
      final withGear =
          await (_db.selectOnly(_db.mediaEquipment)
                ..addColumns([_db.mediaEquipment.mediaId])
                ..where(_db.mediaEquipment.mediaId.isIn(chunk)))
              .get();
      final withTags =
          await (_db.selectOnly(_db.mediaTags)
                ..addColumns([_db.mediaTags.mediaId])
                ..where(_db.mediaTags.mediaId.isIn(chunk)))
              .get();
      out
        ..addAll(rows.map((row) => row.id))
        ..addAll(tagged.map((row) => row.read(_db.mediaSpecies.mediaId)!))
        ..addAll(withPeople.map((row) => row.read(_db.mediaPeople.mediaId)!))
        ..addAll(withGear.map((row) => row.read(_db.mediaEquipment.mediaId)!))
        ..addAll(withTags.map((row) => row.read(_db.mediaTags.mediaId)!));
    }
    return out;
  }

  /// Moves media to [newDiveId] (also the link path for unlinked rows, and
  /// for photos on a trip itself, which leave the trip).
  /// Enrichment rows are join products of media x the OLD dive's profile:
  /// stale after the move, so they are deleted with tombstones (enrichment
  /// is an HLC-synced entity) and recomputed lazily by DiveMediaEnricher
  /// the next time the new dive's media renders.
  ///
  /// One entry in History labelled as a move, or part of the operation
  /// already running (an agent's write) (issue #4527).
  Future<void> reassignMediaToDive(
    List<String> mediaIds,
    String newDiveId,
  ) async {
    if (mediaIds.isEmpty) return;
    await ChangeLogScope.bulk(
      DatabaseService.instance.databaseOrNull,
      label: ChangeLogLabels.moveMedia,
      body: () => _reassign(mediaIds, newDiveId),
    );
  }

  Future<void> _reassign(List<String> mediaIds, String newDiveId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await _dropEnrichmentRows(mediaIds);
      // A move: every dive link goes for the new one (issue #5272), and a
      // photo on a trip itself leaves the trip for the dive: a row is on a
      // dive or on a trip, never both (issue #1746).
      for (final id in mediaIds) {
        await _owners.replaceKind(
          id,
          MediaOwnerKind.dive,
          newDiveId,
          notify: false,
        );
      }
      await (_db.update(_db.media)..where((t) => t.id.isIn(mediaIds))).write(
        MediaCompanion(updatedAt: Value(now)),
      );
      for (final id in mediaIds) {
        await _syncRepository.markRecordPending(
          entityType: 'media',
          recordId: id,
          localUpdatedAt: now,
        );
      }
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Moves each row of [fromDiveById] to [newDiveId] only while it is still
  /// on the dive the map gives it (null: on none) and carries no pinned
  /// time, checked in the same transaction as the move.
  ///
  /// For a background move decided from rows read earlier (the
  /// subscription poll, after its network round-trip and dive lookups): a
  /// row the user moved in between is left where the user put it, and so
  /// is one the user pinned in between (a pin means "here", whatever the
  /// clock says). A check before the call would leave a window the user's
  /// change could land in.
  Future<void> reassignMediaToDiveIfStillOn(
    Map<String, String?> fromDiveById,
    String newDiveId,
  ) async {
    if (fromDiveById.isEmpty) return;
    await ChangeLogScope.bulk(
      DatabaseService.instance.databaseOrNull,
      label: ChangeLogLabels.moveMedia,
      body: () => _db.transaction(() async {
        final still = <String>[];
        for (final chunk in seriesIdChunks([...fromDiveById.keys])) {
          final rows =
              await (_db.selectOnly(_db.media)
                    ..addColumns([_db.media.id])
                    ..where(
                      _db.media.id.isIn(chunk) &
                          _db.media.manualElapsedSeconds.isNull(),
                    ))
                  .get();
          final ids = [for (final row in rows) row.read(_db.media.id)!];
          final owners = await _owners.ownersOfMany(ids);
          for (final id in ids) {
            final dive = owners[id]?.firstOf(MediaOwnerKind.dive);
            if (dive == fromDiveById[id]) still.add(id);
          }
        }
        if (still.isNotEmpty) await _reassign(still, newDiveId);
      }),
    );
  }

  /// Writes what a subscribed feed now says about an entry ([to]) over the
  /// columns where it differs from the row the caller read ([from]), and
  /// nothing else.
  ///
  /// Not [updateMedia], which writes every user column from the caller's
  /// snapshot: a poll reads its rows before a network round-trip and a dive
  /// lookup per entry, and a whole-row write would roll back a move, a
  /// caption or a favourite the user made in between. Only the feed's
  /// columns, and only those the feed changed, so a field it left alone
  /// keeps whatever the row holds now.
  Future<void> updateManifestFields(
    domain.MediaItem from,
    domain.MediaItem to,
  ) async {
    Value<T> changed<T>(T before, T after) =>
        before == after ? Value<T>.absent() : Value(after);
    final changes = MediaCompanion(
      entryKey: changed(from.entryKey, to.entryKey),
      url: changed(from.url, to.url),
      takenAt: changed(
        from.takenAt.millisecondsSinceEpoch,
        to.takenAt.millisecondsSinceEpoch,
      ),
      caption: changed(from.caption, to.caption),
      latitude: changed(from.latitude, to.latitude),
      longitude: changed(from.longitude, to.longitude),
      width: changed(from.width, to.width),
      height: changed(from.height, to.height),
      durationSeconds: changed(from.durationSeconds, to.durationSeconds),
      originalFilename: changed(from.originalFilename, to.originalFilename),
    );
    if (changes.toColumns(false).isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await (_db.update(_db.media)..where((t) => t.id.equals(from.id))).write(
        changes.copyWith(updatedAt: Value(now)),
      );
      await _syncRepository.markRecordPending(
        entityType: 'media',
        recordId: from.id,
        localUpdatedAt: now,
      );
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Removes [mediaIds]' links to dive [diveId] and keeps the rows.
  /// Reached from [MediaUnlinkService] for media another record still
  /// needs; media with no other link is deleted outright instead.
  ///
  /// Drops that dive's enrichment in the same transaction: it was computed
  /// against the dive being left, so keeping it would leave the photo
  /// reporting that dive's depth and elapsed time elsewhere.
  ///
  /// [notify] false tells no one: a caller inside a sitting's write tells
  /// sync once, after its commit.
  Future<void> unlinkFromDive(
    List<String> mediaIds,
    String diveId, {
    bool notify = true,
  }) async {
    if (mediaIds.isEmpty) return;
    await _db.transaction(() async {
      await _dropEnrichmentForDives(mediaIds, {diveId});
      await _unlinkOwner(
        mediaIds,
        MediaOwnerRef(MediaOwnerKind.dive, diveId),
        notify: notify,
      );
    });
  }

  /// Same mechanic for a site, for media another record still needs.
  Future<void> unlinkFromSite(List<String> mediaIds, String siteId) =>
      _unlinkOwner(mediaIds, MediaOwnerRef(MediaOwnerKind.site, siteId));

  /// Links [mediaIds] to [siteId] too (issue #5272).
  Future<void> linkMediaToSite(List<String> mediaIds, String siteId) =>
      _owners.linkAll(mediaIds, MediaOwnerRef(MediaOwnerKind.site, siteId));

  /// Same mechanic for a piece of gear, for media another record still
  /// needs. The check-in link goes with it: a photo off its item backs up
  /// none of that item's check-ins (issue #3355).
  Future<void> unlinkFromEquipment(
    List<String> mediaIds,
    String equipmentId,
  ) async {
    await _unlinkOwner(
      mediaIds,
      MediaOwnerRef(MediaOwnerKind.equipment, equipmentId),
    );
    await _unlinkColumns(
      mediaIds,
      const MediaCompanion(observationId: Value(null)),
    );
  }

  /// Same mechanic for a dive center's own photos (issue #1744).
  Future<void> unlinkFromDiveCenter(List<String> mediaIds, String centerId) =>
      _unlinkOwner(
        mediaIds,
        MediaOwnerRef(MediaOwnerKind.diveCenter, centerId),
      );

  /// Links [mediaIds] to dive center [centerId] too.
  Future<void> linkMediaToDiveCenter(List<String> mediaIds, String centerId) =>
      _owners.linkAll(
        mediaIds,
        MediaOwnerRef(MediaOwnerKind.diveCenter, centerId),
      );

  /// Links [mediaIds] to the gear [equipmentId] too.
  Future<void> linkMediaToEquipment(
    List<String> mediaIds,
    String equipmentId,
  ) => _owners.linkAll(
    mediaIds,
    MediaOwnerRef(MediaOwnerKind.equipment, equipmentId),
  );

  Future<void> _unlinkOwner(
    List<String> mediaIds,
    MediaOwnerRef owner, {
    bool notify = true,
  }) async {
    if (mediaIds.isEmpty) return;
    await _db.transaction(() async {
      for (final id in mediaIds.toSet()) {
        await _owners.unlink(id, owner, notify: false);
      }
    });
    _db.notifyUpdates({TableUpdate.onTable(_db.media)});
    if (notify) SyncEventBus.notifyLocalChange();
  }

  Future<void> _unlinkColumns(
    List<String> mediaIds,
    MediaCompanion changes, {
    bool dropEnrichment = false,
  }) async {
    if (mediaIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      if (dropEnrichment) await _dropEnrichmentRows(mediaIds);
      await (_db.update(_db.media)..where((t) => t.id.isIn(mediaIds))).write(
        changes.copyWith(updatedAt: Value(now)),
      );
      for (final id in mediaIds) {
        await _syncRepository.markRecordPending(
          entityType: 'media',
          recordId: id,
          localUpdatedAt: now,
        );
      }
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Unlinked rows older than [olderThan]. Every source type qualifies: a
  /// row with no dive and no site has no business in the library, unless
  /// the diver kept it there with no place (`retain_in_library`, issue
  /// #5122), or a sync is still to bring the owner an older peer named for
  /// it ([mediaAwaitingOwner], issue #5719). The age guard only exists so
  /// an insert racing this query is never caught mid-flight.
  Future<List<String>> getSweepableOrphanIds({
    required DateTime olderThan,
  }) async {
    final id = _db.media.id;
    final query = _db.selectOnly(_db.media)
      ..addColumns([id])
      ..where(
        isLinkedToLogbook(_db.media).not() &
            _db.media.retainInLibrary.equals(false) &
            _db.media.createdAt.isSmallerThanValue(
              olderThan.millisecondsSinceEpoch,
            ),
      );
    final rows = await query.get();
    if (rows.isEmpty) return const [];
    final awaiting = await mediaAwaitingOwner(_db);
    return [
      for (final r in rows)
        if (!awaiting.contains(r.read(id)!)) r.read(id)!,
    ];
  }

  /// Every row with a content hash, grouped by hash, with the facts that
  /// decide which media store keys it can resolve to (storage GC design,
  /// leak 3). The verify sweep uses it to tell a sibling object some row
  /// still needs from one nothing does.
  ///
  /// [contentHash] limits the read to that hash's rows: the sweep asks again
  /// just before a delete, since a row can start using an object meanwhile.
  Future<Map<String, List<MediaKeyReference>>> getContentReferences({
    String? contentHash,
  }) async {
    // selectOnly projection, for the same reason as below: full rows would
    // drag signature BLOBs into memory for every hashed row.
    final hash = _db.media.contentHash;
    final filename = _db.media.originalFilename;
    final fileType = _db.media.fileType;
    final original = _db.media.remoteUploadedAt;
    final rendition = _db.media.remoteCompressedUploadedAt;
    final query = _db.selectOnly(_db.media)
      ..addColumns([hash, filename, fileType, original, rendition])
      ..where(
        contentHash == null ? hash.isNotNull() : hash.equals(contentHash),
      );
    final out = <String, List<MediaKeyReference>>{};
    for (final row in await query.get()) {
      out
          .putIfAbsent(row.read(hash)!, () => [])
          .add(
            MediaKeyReference(
              originalExtension: StoreKeys.extensionFor(row.read(filename)),
              isVideo: row.read(fileType) == 'video',
              hasOriginalStamp: row.read(original) != null,
              hasRenditionStamp: row.read(rendition) != null,
            ),
          );
    }
    return out;
  }

  /// Rows with a content hash and at least one remote stamp, for the
  /// verify sweep's reverse repair (orphan-prevention spec 6.2). The
  /// extension and media type say which exact keys the row resolves to.
  Future<
    List<
      ({
        String id,
        String contentHash,
        String originalExtension,
        bool isVideo,
        bool hasOriginal,
        bool hasThumb,
        bool hasRendition,
      })
    >
  >
  getRemoteStampedSummaries({String? storeId}) async {
    // selectOnly projection: full rows would drag the imageData BLOB
    // (signature bytes) into memory for every stamped row, and the verify
    // sweep only needs a few scalars.
    final id = _db.media.id;
    final hash = _db.media.contentHash;
    final filename = _db.media.originalFilename;
    final fileType = _db.media.fileType;
    final original = _db.media.remoteUploadedAt;
    final thumb = _db.media.remoteThumbUploadedAt;
    final rendition = _db.media.remoteCompressedUploadedAt;
    final query = _db.selectOnly(_db.media)
      ..addColumns([id, hash, filename, fileType, original, thumb, rendition])
      ..where(
        hash.isNotNull() &
            (original.isNotNull() | thumb.isNotNull() | rendition.isNotNull()) &
            // With [storeId], only stamps made in that store or naming none
            // (issue #3482): another store's stamps say nothing about it.
            (storeId == null
                ? const Constant(true)
                : _db.media.remoteStoreId.isNull() |
                      _db.media.remoteStoreId.equals(storeId)),
      );
    final rows = await query.get();
    return [
      for (final row in rows)
        (
          id: row.read(id)!,
          contentHash: row.read(hash)!,
          originalExtension: StoreKeys.extensionFor(row.read(filename)),
          isVideo: row.read(fileType) == 'video',
          hasOriginal: row.read(original) != null,
          hasThumb: row.read(thumb) != null,
          hasRendition: row.read(rendition) != null,
        ),
    ];
  }

  /// SQLite's default bound-parameter ceiling is 999 on older builds; a
  /// library backfill can queue far more rows than that.
  static const int _labelChunk = 500;

  /// A display label (file name, else caption) for each of [ids] that has
  /// one. Ids with neither, or with no row, are absent.
  ///
  /// selectOnly projection, one query per chunk: the Transfers page names
  /// every queued row, and hydrating a full MediaItem per row would drag the
  /// imageData BLOB in for each and pin it in a provider cache.
  Future<Map<String, String>> getDisplayLabels(Iterable<String> ids) async {
    final all = ids.toSet().toList();
    if (all.isEmpty) return const {};
    final id = _db.media.id;
    final name = _db.media.originalFilename;
    final caption = _db.media.caption;
    final labels = <String, String>{};
    for (var start = 0; start < all.length; start += _labelChunk) {
      final end = (start + _labelChunk).clamp(0, all.length);
      final query = _db.selectOnly(_db.media)
        ..addColumns([id, name, caption])
        ..where(id.isIn(all.sublist(start, end)));
      for (final row in await query.get()) {
        final label = _firstNonBlank(row.read(name), row.read(caption));
        if (label != null) labels[row.read(id)!] = label;
      }
    }
    return labels;
  }

  /// The row's sync clock, or null for an unknown id or a row never marked
  /// pending. A narrow read for diagnostics: the domain entity does not carry
  /// the column, and a stale-merge investigation needs it.
  Future<String?> getSyncHlc(String id) async {
    final hlc = _db.media.hlc;
    final row =
        await (_db.selectOnly(_db.media)
              ..addColumns([hlc])
              ..where(_db.media.id.equals(id)))
            .getSingleOrNull();
    return row?.read(hlc);
  }

  static String? _firstNonBlank(String? first, String? second) {
    if (first != null && first.isNotEmpty) return first;
    if (second != null && second.isNotEmpty) return second;
    return null;
  }

  /// Clears a stale thumb stamp (verify sweep reverse repair). Mirrors
  /// [clearRemoteUploaded].
  Future<void> clearRemoteThumbUploaded(String mediaId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // One transaction: a fact column and the clock that orders it must not
    // be able to come apart. Written separately, a crash between them left
    // the new value under the PREVIOUS group clock and with no pending
    // record, so a later row edit exported it under that stale clock and a
    // peer's older fact beat it (media sync program spec 5.1).
    await _db.transaction(() async {
      await (_db.update(_db.media)..where((t) => t.id.equals(mediaId))).write(
        MediaCompanion(
          remoteThumbUploadedAt: const Value<int?>(null),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markFactsPending(
        entityType: 'media',
        recordId: mediaId,
        localUpdatedAt: now,
        group: SyncFactGroups.mediaUpload,
      );
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Backfill candidates (design spec section 9): device-resident photos
  /// not yet confirmed in the media store, newest first so recent dives
  /// gain protection soonest. Scoped to rows linked to a dive or site, or
  /// chosen as a species cover, so orphaned rows are never uploaded
  /// (orphan-prevention spec section 4.1).
  ///
  /// With [storeId], stamps made in another store do not count as copied.
  /// Unless [takesOver] (this device's store is the one the library
  /// announces), rows stamped in another store are left alone entirely.
  /// A photo library item that [library] covers needs only its thumbnail
  /// (issue #5815).
  Future<List<String>> getBackfillCandidateIds({
    String? storeId,
    bool takesOver = true,
    LibraryThumbnailRule library = LibraryThumbnailRule.off,
  }) async {
    final id = _db.media.id;
    final query = _db.selectOnly(_db.media)
      ..addColumns([id])
      ..where(
        _uploadEligible(await _syncRepository.getDeviceId()) &
            _inReach(storeId, takesOver: takesOver) &
            _uploadDone(storeId, library).not(),
      )
      ..orderBy([OrderingTerm.desc(_db.media.takenAt)]);
    final rows = await query.get();
    return rows.map((r) => r.read(id)!).toList();
  }

  /// Whether [mediaId] is one a backfill would upload now: eligible, in
  /// reach and not copied to [storeId] yet, by the same rule and with the
  /// same [storeId] and [takesOver] as [getBackfillCandidateIds] (issue
  /// #5771). For a caller that just made a row eligible and queues it
  /// itself rather than waiting for the next backfill.
  Future<bool> isUploadCandidate(
    String mediaId, {
    String? storeId,
    bool takesOver = true,
    LibraryThumbnailRule library = LibraryThumbnailRule.off,
  }) async {
    final id = _db.media.id;
    final query = _db.selectOnly(_db.media)
      ..addColumns([id])
      ..where(
        _db.media.id.equals(mediaId) &
            _uploadEligible(await _syncRepository.getDeviceId()) &
            _inReach(storeId, takesOver: takesOver) &
            _uploadDone(storeId, library).not(),
      );
    return (await query.getSingleOrNull()) != null;
  }

  /// How many of the rows the media store would ever hold are copied there
  /// (issue #3482): the same rule as [getBackfillCandidateIds], so what is
  /// left to copy is exactly what a backfill would upload.
  Future<({int copied, int total})> countUploadProgress({
    String? storeId,
    bool takesOver = true,
    LibraryThumbnailRule library = LibraryThumbnailRule.off,
  }) async {
    final eligible =
        _uploadEligible(await _syncRepository.getDeviceId()) &
        _inReach(storeId, takesOver: takesOver);
    final done = _uploadDone(storeId, library);
    final total = countAll(filter: eligible);
    final copied = countAll(filter: eligible & done);
    final row = await (_db.selectOnly(
      _db.media,
    )..addColumns([total, copied])).getSingle();
    return (copied: row.read(copied) ?? 0, total: row.read(total) ?? 0);
  }

  /// How many logbook photos and videos, and species covers, only [storeId]
  /// holds (issues #3482, #5771): cloud-backed rows whose stamps were made
  /// there or name no store. A device that moves its copies to another store
  /// can no longer open them.
  Future<int> countHeldOnlyInStore(String storeId) async {
    final held = countAll(
      filter:
          _keptInCloudCopies &
          _db.media.sourceType.equals('mediaStore') &
          (_db.media.remoteStoreId.isNull() |
              _db.media.remoteStoreId.equals(storeId)),
    );
    final row = await (_db.selectOnly(
      _db.media,
    )..addColumns([held])).getSingle();
    return row.read(held) ?? 0;
  }

  /// The rows cloud copies are for, whoever uploads them: on a record of
  /// the logbook, or a photo that is the live cover of a species (issue
  /// #5771). A cover kept with no place is uploaded only as a photo: a
  /// species is never worth a whole video's upload. Shared by
  /// [_uploadEligible] and [countHeldOnlyInStore], so what is uploaded is
  /// what a store switch warns about.
  Expression<bool> get _keptInCloudCopies =>
      isLinkedToLogbook(_db.media) |
      (isSpeciesCover(_db.media) & _db.media.fileType.equals('photo'));

  /// Rows the media store holds a copy of once uploaded: linked to the
  /// logbook or a photo that is the cover of a species (the one row kept
  /// with no place that is uploaded, issue #5771), and this device's own
  /// (or from before origin tracking).
  ///
  /// A row another device imported is that device's to upload: this one
  /// cannot read its path, so enqueueing it only manufactures a "source
  /// unavailable" failure. Rows from before origin tracking carry no id and
  /// keep today's verdict.
  Expression<bool> _uploadEligible(String thisDevice) =>
      _keptInCloudCopies &
      (_db.media.originDeviceId.isNull() |
          _db.media.originDeviceId.equals(thisDevice)) &
      // Photos from any uploadable source.
      ((_db.media.fileType.equals('photo') &
              _db.media.sourceType.isIn([
                'platformGallery',
                'localFile',
                'serviceConnector',
              ])) |
          // Gallery, local and connector videos.
          (_db.media.fileType.equals('video') &
              _db.media.sourceType.isIn([
                'platformGallery',
                'localFile',
                'serviceConnector',
              ])));

  /// Whether an eligible row's copy is complete.
  ///
  /// Photos, and gallery and local videos, upload their original (or a
  /// compressed rendition), so either stamp completes them. Without the
  /// video branch a local video could never be uploaded after the fact and
  /// would show a permanent not-backed-up badge.
  ///
  /// Connector videos and connector rows of any non-Lightroom account
  /// (Immich, even a removed one) are thumb-only, so the thumb stamp
  /// completes them. They never get remoteUploadedAt: judging them by it
  /// would re-enqueue them on every backfill. SQL twin of isThumbOnlyMedia.
  ///
  /// A photo library item that [library] covers is done with any stamp, as
  /// in isBackedUp.
  ///
  /// With [storeId], only stamps made in that store, or naming no store,
  /// count: the same view as stampsInStore.
  Expression<bool> _uploadDone(String? storeId, LibraryThumbnailRule library) {
    final m = _db.media;
    final accounts = _db.connectedAccounts;
    final lightroomAccounts = _db.selectOnly(accounts)
      ..addColumns([accounts.id])
      ..where(accounts.kind.equals(AccountKind.adobeLightroom.name));
    // isNotNull first: NOT IN on a NULL id is NULL, not false, and a NULL
    // here would drop legacy rows (no account id) from both branches below.
    final thumbOnly =
        m.sourceType.equals('serviceConnector') &
        (m.fileType.equals('video') |
            (m.connectorAccountId.isNotNull() &
                m.connectorAccountId.isNotInQuery(lightroomAccounts)));
    final covered = coveredByLibraryRule(m, library);
    final stamped =
        (covered & _anyStamp) |
        (covered.not() &
            thumbOnly.not() &
            (m.fileType.equals('photo') |
                m.sourceType.isIn(['platformGallery', 'localFile'])) &
            (m.remoteUploadedAt.isNotNull() |
                m.remoteCompressedUploadedAt.isNotNull())) |
        (thumbOnly & m.remoteThumbUploadedAt.isNotNull());
    if (storeId == null) return stamped;
    return stamped &
        (_db.media.remoteStoreId.isNull() |
            _db.media.remoteStoreId.equals(storeId));
  }

  /// The rows a device attached to [storeId] may upload (issue #3569): all
  /// of them when it [takesOver], else none stamped in another store. The
  /// same rule as stampedElsewhere.
  Expression<bool> _inReach(String? storeId, {required bool takesOver}) {
    if (storeId == null || takesOver) return const Constant(true);
    final stampedElsewhere =
        _db.media.remoteStoreId.isNotNull() &
        _db.media.remoteStoreId.equals(storeId).not() &
        _anyStamp;
    return stampedElsewhere.not();
  }

  /// Whether the row carries any upload stamp, in whichever store: the
  /// stamp half of stampedElsewhere, shared by [_inReach] and
  /// [_storeColumns] so the two cannot disagree.
  Expression<bool> get _anyStamp =>
      _db.media.remoteUploadedAt.isNotNull() |
      _db.media.remoteThumbUploadedAt.isNotNull() |
      _db.media.remoteCompressedUploadedAt.isNotNull();

  /// What a stamp for [storeId] writes besides itself (issue #3482): the
  /// store, and when the row's stamps were made in another store, those
  /// stamps cleared, since they say nothing about this one. A null
  /// [storeId] leaves the store as it is. Read inside the stamp's
  /// transaction, which is where the take-over decision is made (issue
  /// #3569): null, write nothing, when another store holds the row's stamps
  /// and this one does not [takesOver], so an upload that started before
  /// another device took the row over cannot undo that. [takesOver] is
  /// asked here, inside the transaction and only for such a row, so the
  /// answer cannot go stale before the write; null takes over.
  Future<MediaCompanion?> _storeColumns(
    String mediaId,
    String? storeId, {
    Future<bool> Function()? takesOver,
  }) async {
    if (storeId == null) return const MediaCompanion();
    final m = _db.media;
    final stamped = _anyStamp;
    final current =
        await (_db.selectOnly(m)
              ..addColumns([m.remoteStoreId, stamped])
              ..where(m.id.equals(mediaId)))
            .getSingleOrNull();
    final owner = current?.read(m.remoteStoreId);
    if (owner == null || owner == storeId) {
      return MediaCompanion(remoteStoreId: Value(storeId));
    }
    if ((current!.read(stamped) ?? false) &&
        !(await takesOver?.call() ?? true)) {
      return null;
    }
    return MediaCompanion(
      remoteStoreId: Value(storeId),
      remoteUploadedAt: const Value(null),
      remoteThumbUploadedAt: const Value(null),
      remoteCompressedUploadedAt: const Value(null),
      compressedLevel: const Value(null),
      compressedSizeBytes: const Value(null),
    );
  }

  /// Names [storeId] as the store of every stamped row that names none
  /// (issue #3482), before this device moves to another store: those stamps
  /// were made in [storeId], and left unclaimed they would count for the
  /// next one. Only rows whose upload facts this device wrote last are
  /// claimed: another device's unclaimed stamps were made in whichever store
  /// that device was on, which this one cannot know. The claimed rows sync
  /// under one new upload clock. Returns how many rows were claimed.
  Future<int> claimUnownedStamps(String storeId) async {
    final node = await _syncRepository.localNodeId();
    if (node == null) return 0;
    final id = _db.media.id;
    final escaped = node.replaceAllMapped(
      RegExp(r'[\\%_]'),
      (m) => '\\${m[0]}',
    );
    // A null upload clock falls back to the row clock (spec 5.1).
    final writtenHere = coalesce([
      _db.media.uploadFactsHlc,
      _db.media.hlc,
    ]).like('%:$escaped', escapeChar: r'\');
    final unclaimed =
        _db.media.remoteStoreId.isNull() &
        (_db.media.remoteUploadedAt.isNotNull() |
            _db.media.remoteThumbUploadedAt.isNotNull() |
            _db.media.remoteCompressedUploadedAt.isNotNull()) &
        writtenHere;
    final now = DateTime.now().millisecondsSinceEpoch;
    final ids = await _db.transaction(() async {
      final ids =
          await (_db.selectOnly(_db.media)
                ..addColumns([id])
                ..where(unclaimed))
              .map((r) => r.read(id)!)
              .get();
      if (ids.isEmpty) return ids;
      // The same predicate, not `id IN (...)`: a large library would bind
      // more ids than SQLite allows in one statement. The transaction keeps
      // the two reads of it the same set.
      await (_db.update(_db.media)..where((_) => unclaimed)).write(
        MediaCompanion(remoteStoreId: Value(storeId), updatedAt: Value(now)),
      );
      await _syncRepository.markFactsPendingForAll(
        entityType: 'media',
        recordIds: ids,
        localUpdatedAt: now,
        group: SyncFactGroups.mediaUpload,
      );
      return ids;
    });
    if (ids.isNotEmpty) SyncEventBus.notifyLocalChange();
    return ids.length;
  }

  /// Confirms the thumbnail object exists in the media store.
  ///
  /// Returns whether it was written: false, with nothing written, when
  /// another store holds the row's stamps and [takesOver], asked inside
  /// the transaction, answers false.
  Future<bool> stampRemoteThumbUploaded(
    String mediaId, {
    required DateTime uploadedAt,
    String? storeId,
    Future<bool> Function()? takesOver,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // One transaction: a fact column and the clock that orders it must not
    // be able to come apart. Written separately, a crash between them left
    // the new value under the PREVIOUS group clock and with no pending
    // record, so a later row edit exported it under that stale clock and a
    // peer's older fact beat it (media sync program spec 5.1).
    final applied = await _db.transaction(() async {
      final base = await _storeColumns(mediaId, storeId, takesOver: takesOver);
      if (base == null) return false;
      await (_db.update(_db.media)..where((t) => t.id.equals(mediaId))).write(
        base.copyWith(
          remoteThumbUploadedAt: Value(uploadedAt.millisecondsSinceEpoch),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markFactsPending(
        entityType: 'media',
        recordId: mediaId,
        localUpdatedAt: now,
        group: SyncFactGroups.mediaUpload,
      );
      return true;
    });
    if (applied) SyncEventBus.notifyLocalChange();
    return applied;
  }

  /// Confirms a compressed rendition exists in the store, recording which
  /// level produced it (first-writer-wins) and its byte size.
  ///
  /// Returns whether it was written: false, with nothing written, when
  /// another store holds the row's stamps and [takesOver], asked inside
  /// the transaction, answers false.
  Future<bool> stampRemoteCompressedUploaded(
    String mediaId, {
    required DateTime uploadedAt,
    required String level,
    required int sizeBytes,
    String? storeId,
    Future<bool> Function()? takesOver,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // One transaction: a fact column and the clock that orders it must not
    // be able to come apart. Written separately, a crash between them left
    // the new value under the PREVIOUS group clock and with no pending
    // record, so a later row edit exported it under that stale clock and a
    // peer's older fact beat it (media sync program spec 5.1).
    final applied = await _db.transaction(() async {
      final base = await _storeColumns(mediaId, storeId, takesOver: takesOver);
      if (base == null) return false;
      await (_db.update(_db.media)..where((t) => t.id.equals(mediaId))).write(
        base.copyWith(
          remoteCompressedUploadedAt: Value(uploadedAt.millisecondsSinceEpoch),
          compressedLevel: Value(level),
          compressedSizeBytes: Value(sizeBytes),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markFactsPending(
        entityType: 'media',
        recordId: mediaId,
        localUpdatedAt: now,
        group: SyncFactGroups.mediaUpload,
      );
      return true;
    });
    if (applied) SyncEventBus.notifyLocalChange();
    return applied;
  }

  /// Clears the original-upload stamp (used when a re-upload override
  /// switches an item from original to compressed).
  Future<void> clearRemoteUploaded(String mediaId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // One transaction: a fact column and the clock that orders it must not
    // be able to come apart. Written separately, a crash between them left
    // the new value under the PREVIOUS group clock and with no pending
    // record, so a later row edit exported it under that stale clock and a
    // peer's older fact beat it (media sync program spec 5.1).
    await _db.transaction(() async {
      await (_db.update(_db.media)..where((t) => t.id.equals(mediaId))).write(
        MediaCompanion(
          remoteUploadedAt: const Value<int?>(null),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markFactsPending(
        entityType: 'media',
        recordId: mediaId,
        localUpdatedAt: now,
        group: SyncFactGroups.mediaUpload,
      );
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Clears the compressed-rendition stamps (override switching to original).
  Future<void> clearRemoteCompressed(String mediaId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // One transaction: a fact column and the clock that orders it must not
    // be able to come apart. Written separately, a crash between them left
    // the new value under the PREVIOUS group clock and with no pending
    // record, so a later row edit exported it under that stale clock and a
    // peer's older fact beat it (media sync program spec 5.1).
    await _db.transaction(() async {
      await (_db.update(_db.media)..where((t) => t.id.equals(mediaId))).write(
        MediaCompanion(
          remoteCompressedUploadedAt: const Value<int?>(null),
          compressedLevel: const Value<String?>(null),
          compressedSizeBytes: const Value<int?>(null),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markFactsPending(
        entityType: 'media',
        recordId: mediaId,
        localUpdatedAt: now,
        group: SyncFactGroups.mediaUpload,
      );
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Number of media rows sharing [contentHash] that still want the original
  /// object (remote_uploaded_at set). Guards a targeted delete.
  Future<int> countRowsWithOriginal(String contentHash) async {
    final count = _db.media.id.count();
    final query = _db.selectOnly(_db.media)
      ..addColumns([count])
      ..where(
        _db.media.contentHash.equals(contentHash) &
            _db.media.remoteUploadedAt.isNotNull(),
      );
    return (await query.getSingle()).read(count) ?? 0;
  }

  /// Number of media rows sharing [contentHash] that still want the rendition.
  Future<int> countRowsWithRendition(String contentHash) async {
    final count = _db.media.id.count();
    final query = _db.selectOnly(_db.media)
      ..addColumns([count])
      ..where(
        _db.media.contentHash.equals(contentHash) &
            _db.media.remoteCompressedUploadedAt.isNotNull(),
      );
    return (await query.getSingle()).read(count) ?? 0;
  }

  /// Number of media rows referencing [contentHash] at all - uploaded or
  /// not. The delete fast path's drain-time refcount (orphan-prevention
  /// spec 5.3): deliberately broader than [countRowsWithOriginal] because
  /// skipping a blob delete is free while a wrong delete costs a re-upload.
  Future<int> countRowsWithHash(String contentHash) async {
    final count = _db.media.id.count();
    final query = _db.selectOnly(_db.media)
      ..addColumns([count])
      ..where(_db.media.contentHash.equals(contentHash));
    return (await query.getSingle()).read(count) ?? 0;
  }

  /// Number of media rows whose bookmark is [bookmarkRef]: none once the
  /// write that pointed a row at it has rolled back (issue #4527).
  Future<int> countRowsWithBookmarkRef(String bookmarkRef) async {
    final count = _db.media.id.count();
    final query = _db.selectOnly(_db.media)
      ..addColumns([count])
      ..where(_db.media.bookmarkRef.equals(bookmarkRef));
    return (await query.getSingle()).read(count) ?? 0;
  }
}
