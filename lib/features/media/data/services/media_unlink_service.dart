import 'package:drift/drift.dart' show Variable;
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/features/equipment/data/repositories/gear_photo_repository.dart';
import 'package:submersion/features/media/data/repositories/dive_center_media_repository.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

/// What an unlink actually did, so the caller can report it.
///
/// The three outcome types stay distinct because each unlink path leaves a
/// different link behind, but they share one field name: [keptLinked] counts
/// rows SOME OTHER attachment still needed, whatever that attachment is. The
/// field was named for the site case until equipment attachments landed
/// (issue #1517), at which point the name claimed more than it knew: a row
/// can now be kept because a piece of gear still files it.
class UnlinkOutcome {
  const UnlinkOutcome({required this.deleted, required this.keptLinked});

  /// Rows removed from the library entirely.
  final int deleted;

  /// Rows a dive site or a piece of equipment still needed, kept with only
  /// the dive link cleared.
  final int keptLinked;

  int get total => deleted + keptLinked;
}

/// What a site unlink did. Kept separate from [UnlinkOutcome] because the
/// carve-out runs the other way: here it is the DIVE (or the equipment) that
/// can still need the row.
class SiteUnlinkOutcome {
  const SiteUnlinkOutcome({required this.deleted, required this.keptLinked});

  final int deleted;

  /// Rows a dive or a piece of equipment still needed, kept with only the
  /// site link cleared.
  final int keptLinked;

  int get total => deleted + keptLinked;
}

/// What an equipment unlink did. A third outcome type rather than a reused
/// one for the same reason [SiteUnlinkOutcome] exists: the carve-out names
/// what still needs the row, and here that is a dive or a site.
class EquipmentUnlinkOutcome {
  const EquipmentUnlinkOutcome({
    required this.deleted,
    required this.keptLinked,
  });

  final int deleted;

  /// Rows a dive or a site still needed, kept with only the equipment link
  /// cleared.
  final int keptLinked;

  int get total => deleted + keptLinked;
}

/// What a dive center unlink did (issue #1744). The carve-out names what
/// still needs the row: a dive, a site or a piece of gear.
class DiveCenterUnlinkOutcome {
  const DiveCenterUnlinkOutcome({
    required this.deleted,
    required this.keptLinked,
  });

  final int deleted;

  /// Rows a dive, site or piece of gear still needed, kept with only the
  /// center link cleared.
  final int keptLinked;

  int get total => deleted + keptLinked;
}

/// The single implementation of "unlink media from a dive or a site",
/// shared by the Media section's selection bar and the dive and site detail
/// pages, so they can never drift apart on what unlinking means.
///
/// Unlinking removes the media from the library: the row, the cloud proxies
/// and the thumbnails, with a sync tombstone so the removal reaches the
/// user's other devices. It never touches the ORIGINAL source file. Nothing
/// on this path reads or writes `filePath`/`localPath`; the remote deletes
/// are keyed on `contentHash` and only ever address objects Submersion
/// uploaded. Re-linking the same file rebuilds the proxies and thumbnails
/// from it.
///
/// Media a dive site still references is the exception: it keeps the older
/// behaviour of merely clearing the dive link. That mirrors the
/// dive-deletion cascade's carve-out, and stops a dive-scoped action from
/// destroying a site's only photo as a side effect.
class MediaUnlinkService {
  MediaUnlinkService({
    required this.repository,
    required this.deleteMedia,
    this.deleteMediaUndrained,
    this.deleteMediaHeld,
    this.drainDeletes,
    GearPhotoRepository? gearPhotos,
    DiveCenterMediaRepository? diveCenterMedia,
    CoverPhotoRepository? covers,
  }) : _gearPhotos = gearPhotos,
       _diveCenterMedia = diveCenterMedia,
       _covers = covers;

  final MediaRepository repository;

  /// Clears a gear item's cover when its photo leaves (issue #3355).
  final GearPhotoRepository? _gearPhotos;

  /// Clears a site's, dive's or trip's cover when its photo leaves the
  /// record it stands for (issue #2023).
  final CoverPhotoRepository? _covers;

  Future<void> _clearCovers(List<String> mediaIds) =>
      (_covers ?? CoverPhotoRepository()).clearCoversNaming(mediaIds);

  /// The center partition (issue #1744); defaults to the app's.
  final DiveCenterMediaRepository? _diveCenterMedia;

  /// The destructive half, injected rather than called directly: the real
  /// wiring is MediaDeletionCoordinator, which enqueues the remote blob
  /// delete intent BEFORE the row dies (the queue is a separate database,
  /// so no cross-DB transaction exists and this ordering makes the only
  /// crash window harmless).
  final Future<void> Function(List<String> ids) deleteMedia;

  /// [deleteMedia] without the media store's drain, for a delete filed as
  /// one History entry: the worker's other transfers must not be filed
  /// under it. [drainDeletes] runs once the entry has closed. Without
  /// these, [deleteMedia] is used and nothing more is drained. The drain is
  /// started, not awaited.
  final Future<void> Function(List<String> ids)? deleteMediaUndrained;

  /// [deleteMedia] for a delete inside a transaction that can still roll
  /// back: it leaves the worker for [drainDeletes] and purges only what this
  /// device remakes. A final delete's purge waits for a running species
  /// analysis of those photos, which writes outside the transaction, so it
  /// would wait on the transaction's lock forever.
  final Future<void> Function(List<String> ids)? deleteMediaHeld;
  final Future<void> Function()? drainDeletes;

  /// Removes [mediaIds] from dive [diveId] (issue #5272: a photo can be on
  /// several records, and only this one's link goes).
  Future<UnlinkOutcome> unlinkFromDive(
    List<String> mediaIds, {
    required String diveId,
  }) async {
    if (mediaIds.isEmpty) {
      return const UnlinkOutcome(deleted: 0, keptLinked: 0);
    }
    final split = await repository.partitionForDiveUnlink(mediaIds, diveId);

    // Kept first: it is the non-destructive half, so if the delete throws,
    // the site's media has already been correctly detached rather than left
    // pointing at a dive the user meant to leave.
    if (split.keptIds.isNotEmpty) {
      await repository.unlinkFromDive(split.keptIds, diveId);
    }
    if (split.deletable.isNotEmpty) {
      await deleteMedia(split.deletable);
    }
    await _clearCovers(mediaIds);

    return UnlinkOutcome(
      deleted: split.deletable.length,
      keptLinked: split.keptIds.length,
    );
  }

  /// Of [mediaIds], those that would actually lose something a user entered
  /// and no source file carries. Callers warn before unlinking when this is
  /// non-empty, and go straight through when it is not.
  ///
  /// Scoped to the rows this unlink would DELETE, not everything selected: a
  /// site-linked row survives, so its caption and favorite survive with it,
  /// and warning about them would be false.
  Future<Set<String>> idsWithUserMetadataAtRisk(
    List<String> mediaIds, {
    required String diveId,
  }) async {
    if (mediaIds.isEmpty) return {};
    final split = await repository.partitionForDiveUnlink(mediaIds, diveId);
    if (split.deletable.isEmpty) return {};
    return repository.idsWithUserMetadata(split.deletable);
  }

  /// The site-scoped twin of [unlinkFromDive]: rows a dive still references
  /// keep their row with the site link cleared, everything else leaves the
  /// library through the same destructive path.
  Future<SiteUnlinkOutcome> unlinkFromSite(
    List<String> mediaIds, {
    required String siteId,
  }) async {
    if (mediaIds.isEmpty) {
      return const SiteUnlinkOutcome(deleted: 0, keptLinked: 0);
    }
    final split = await repository.partitionForSiteUnlink(mediaIds, siteId);
    if (split.keptIds.isNotEmpty) {
      await repository.unlinkFromSite(split.keptIds, siteId);
    }
    if (split.deletable.isNotEmpty) {
      await deleteMedia(split.deletable);
    }
    await _clearCovers(mediaIds);
    return SiteUnlinkOutcome(
      deleted: split.deletable.length,
      keptLinked: split.keptIds.length,
    );
  }

  /// The trip twin of [unlinkFromSite] (issue #1746): rows a dive, site or
  /// gear item still links keep their row with the trip cleared, the rest
  /// leave the library through the same destructive path.
  Future<void> unlinkFromTrip(
    List<String> mediaIds, {
    required String tripId,
  }) async {
    if (mediaIds.isEmpty) return;
    final owner = MediaOwnerRef(MediaOwnerKind.trip, tripId);
    final linked = await repository.partitionForOwnerUnlink(mediaIds, owner);
    // A photo the diver kept in the library (issue #5122) stays too, with
    // no place, as the trip unlink always kept it.
    final retained = {
      for (final item in await repository.getMediaByIds(linked.deletable))
        if (item.retainInLibrary) item.id,
    };
    final split = (
      keptIds: [...linked.keptIds, ...retained],
      deletable: [
        for (final id in linked.deletable)
          if (!retained.contains(id)) id,
      ],
    );
    if (split.keptIds.isNotEmpty) {
      final links = MediaOwnerLinkRepository();
      for (final id in split.keptIds) {
        await links.unlink(id, owner);
      }
    }
    if (split.deletable.isNotEmpty) await deleteMedia(split.deletable);
    await _clearCovers(mediaIds);
  }

  /// The trip viewer's and the trip sitting's Unlink (issue #1746): each of
  /// [mediaIds] leaves its home on the trip, a dive photo its dive
  /// ([unlinkFromDive]) and a photo on the trip itself the trip
  /// ([unlinkFromTrip]).
  ///
  /// A dive photo leaves each of the trip's dives (its side trips'
  /// included) it is on, never a dive of another trip.
  Future<void> unlinkFromTripPhotos(
    List<String> mediaIds, {
    required String tripId,
  }) async {
    if (mediaIds.isEmpty) return;
    final tripDiveIds = await _tripDiveIds(tripId);
    for (final (diveId, ids) in await _tripPhotoDives(mediaIds, tripDiveIds)) {
      await unlinkFromDive(ids, diveId: diveId);
    }
    final onTrip = await _onTripItself(mediaIds, tripId);
    if (onTrip.isNotEmpty) await unlinkFromTrip(onTrip, tripId: tripId);
  }

  /// The dives of [tripId] and of its side trips (issue #3658).
  Future<Set<String>> _tripDiveIds(String tripId) async {
    final rows = await DatabaseService.instance.database
        .customSelect(
          'SELECT id FROM dives WHERE trip_id = ? OR trip_id IN '
          '(SELECT id FROM trips WHERE parent_trip_id = ?)',
          variables: [Variable.withString(tripId), Variable.withString(tripId)],
        )
        .get();
    return {for (final r in rows) r.read<String>('id')};
  }

  /// [mediaIds] grouped by each of [tripDiveIds] they are on.
  Future<List<(String, List<String>)>> _tripPhotoDives(
    List<String> mediaIds,
    Set<String> tripDiveIds,
  ) async {
    final owners = await MediaOwnerLinkRepository().ownersOfMany(mediaIds);
    final byDive = <String, List<String>>{};
    for (final id in mediaIds) {
      for (final dive in owners[id]?.idsOf(MediaOwnerKind.dive) ?? const []) {
        if (tripDiveIds.contains(dive)) (byDive[dive] ??= []).add(id);
      }
    }
    return [for (final e in byDive.entries) (e.key, e.value)];
  }

  /// Of [mediaIds], those on trip [tripId] itself.
  Future<List<String>> _onTripItself(
    List<String> mediaIds,
    String tripId,
  ) async {
    final owners = await MediaOwnerLinkRepository().ownersOfMany(mediaIds);
    final owner = MediaOwnerRef(MediaOwnerKind.trip, tripId);
    return [
      for (final id in mediaIds)
        if (owners[id]?.has(owner) ?? false) id,
    ];
  }

  /// [idsWithUserMetadataAtRisk] for the trip viewer's Unlink
  /// ([unlinkFromTripPhotos]): a dive photo the dive unlink would delete,
  /// or a trip photo the trip unlink would delete, with details saved only
  /// in Submersion.
  Future<Set<String>> idsWithUserMetadataAtRiskForTripPhotos(
    List<String> mediaIds, {
    required String tripId,
  }) async {
    if (mediaIds.isEmpty) return {};
    final tripDiveIds = await _tripDiveIds(tripId);
    // A photo is at risk when it is on nothing outside this trip.
    final owners = await MediaOwnerLinkRepository().ownersOfMany(mediaIds);
    final deletable = [
      for (final id in mediaIds)
        if ((owners[id] ?? MediaOwners.none).refs.every(
          (r) =>
              (r.kind == MediaOwnerKind.dive && tripDiveIds.contains(r.id)) ||
              (r.kind == MediaOwnerKind.trip && r.id == tripId),
        ))
          id,
    ];
    if (deletable.isEmpty) return {};
    return repository.idsWithUserMetadata(deletable);
  }

  /// The dive center twin of [unlinkFromSite] (issue #1744): rows a dive,
  /// site or piece of gear still references keep their row with the center
  /// link cleared, everything else leaves the library through the same
  /// destructive path. The original file is never touched.
  ///
  /// With [centerId], a row another center has taken since is left alone.
  Future<DiveCenterUnlinkOutcome> unlinkFromDiveCenter(
    List<String> mediaIds, {
    required String centerId,
  }) async {
    if (mediaIds.isEmpty) {
      return const DiveCenterUnlinkOutcome(deleted: 0, keptLinked: 0);
    }
    final split = await (_diveCenterMedia ?? DiveCenterMediaRepository())
        .partitionForDiveCenterUnlink(mediaIds, centerId: centerId);
    if (split.keptIds.isNotEmpty) {
      await repository.unlinkFromDiveCenter(split.keptIds, centerId);
    }
    if (split.deletable.isNotEmpty) {
      await deleteMedia(split.deletable);
    }
    await _clearCovers(mediaIds);
    return DiveCenterUnlinkOutcome(
      deleted: split.deletable.length,
      keptLinked: split.keptIds.length,
    );
  }

  /// The media library's Unlink: every link of every row goes, through the
  /// injected [deleteMedia], as one labelled entry in History (issue #4527).
  /// A gear item whose cover was one of them loses that cover, as the Gear
  /// tab's Remove clears it. Only the library's own bulk action comes here;
  /// the other callers of the deletion path keep their History as it is.
  Future<void> unlinkFromLibrary(List<String> mediaIds) async {
    if (mediaIds.isEmpty) return;
    await ChangeLogScope.bulk(
      DatabaseService.instance.databaseOrNull,
      label: ChangeLogLabels.unlinkMedia,
      body: () async {
        await (deleteMediaUndrained ?? deleteMedia)(mediaIds);
        await (_gearPhotos ?? GearPhotoRepository()).clearCoversNaming(
          mediaIds,
        );
        await _clearCovers(mediaIds);
      },
    );
    _drainAfterEntry();
  }

  /// [unlinkFromLibrary]'s work with no History entry of its own: for a
  /// write already inside one, the photo viewer's held Unlink saved with the
  /// photo's other changes (issue #5126). Every link of every row goes
  /// through [deleteMedia], and a gear item whose cover was one of them
  /// loses that cover.
  Future<void> unlinkEverywhere(List<String> mediaIds) async {
    if (mediaIds.isEmpty) return;
    await deleteMedia(mediaIds);
    await (_gearPhotos ?? GearPhotoRepository()).clearCoversNaming(mediaIds);
    await _clearCovers(mediaIds);
  }

  /// The Media screen's Gear tab Remove: [unlinkFromEquipment] as one
  /// labelled entry in History (issue #4527), written in one transaction so
  /// a delete that fails leaves no photo half removed.
  Future<EquipmentUnlinkOutcome> removeGearPhotos(
    List<String> mediaIds, {
    String? equipmentId,
  }) async {
    if (mediaIds.isEmpty) {
      return const EquipmentUnlinkOutcome(deleted: 0, keptLinked: 0);
    }
    final db = DatabaseService.instance.databaseOrNull;
    Future<EquipmentUnlinkOutcome> work() => _unlinkFromEquipment(
      mediaIds,
      equipmentId,
      deleteMediaHeld ?? deleteMedia,
    );
    final outcome = await ChangeLogScope.bulk(
      db,
      label: ChangeLogLabels.removeGearPhotos,
      body: () => db == null ? work() : db.transaction(work),
    );
    _drainAfterEntry();
    return outcome;
  }

  /// Starts the media store's drain once the History entry has closed, and
  /// does not wait for it: the drain takes the whole transfer queue, uploads
  /// included, and the diver's action is done once the rows are.
  void _drainAfterEntry() {
    final drain = drainDeletes;
    if (drain == null) return;
    // Future.sync: a drain that throws before returning its future is logged
    // too, rather than failing an action whose rows are already gone.
    logFailure(Future.sync(drain), MediaUnlinkService, 'drain the media store');
  }

  /// The equipment twin of [unlinkFromSite]: rows a dive or site still
  /// references keep their row with the equipment link cleared, everything
  /// else leaves the library through the same destructive path.
  ///
  /// With no [equipmentId] (the Gear gallery, a check-in's photos), each
  /// photo leaves every gear item it is on.
  Future<EquipmentUnlinkOutcome> unlinkFromEquipment(
    List<String> mediaIds, {
    String? equipmentId,
  }) => _unlinkFromEquipment(mediaIds, equipmentId, deleteMedia);

  Future<EquipmentUnlinkOutcome> _unlinkFromEquipment(
    List<String> mediaIds,
    String? equipmentId,
    Future<void> Function(List<String> ids) delete,
  ) async {
    if (mediaIds.isEmpty) {
      return const EquipmentUnlinkOutcome(deleted: 0, keptLinked: 0);
    }
    final owners = await MediaOwnerLinkRepository().ownersOfMany(mediaIds);
    List<String> gearOf(String id) => equipmentId != null
        ? [equipmentId]
        : (owners[id] ?? MediaOwners.none).idsOf(MediaOwnerKind.equipment);
    final keptIds = <String>[];
    final deletable = <String>[];
    for (final id in mediaIds.toSet()) {
      var rest = owners[id] ?? MediaOwners.none;
      for (final gear in gearOf(id)) {
        rest = rest.removing(MediaOwnerRef(MediaOwnerKind.equipment, gear));
      }
      (rest.isNotEmpty ? keptIds : deletable).add(id);
    }
    final split = (deletable: deletable, keptIds: keptIds);
    for (final id in split.keptIds) {
      for (final gear in gearOf(id)) {
        await repository.unlinkFromEquipment([id], gear);
      }
    }
    if (split.deletable.isNotEmpty) {
      await delete(split.deletable);
    }
    await (_gearPhotos ?? GearPhotoRepository()).clearCoversNaming(mediaIds);
    await _clearCovers(mediaIds);
    return EquipmentUnlinkOutcome(
      deleted: split.deletable.length,
      keptLinked: split.keptIds.length,
    );
  }

  /// [idsWithUserMetadataAtRisk] for the site path: only rows the site
  /// unlink would delete can lose the details saved only in Submersion.
  Future<Set<String>> idsWithUserMetadataAtRiskForSite(
    List<String> mediaIds, {
    required String siteId,
  }) async {
    if (mediaIds.isEmpty) return {};
    final split = await repository.partitionForSiteUnlink(mediaIds, siteId);
    if (split.deletable.isEmpty) return {};
    return repository.idsWithUserMetadata(split.deletable);
  }

  /// [idsWithUserMetadataAtRisk] for the dive center path (issue #1744):
  /// only rows the center unlink would delete can lose the details saved
  /// only in Submersion.
  Future<Set<String>> idsWithUserMetadataAtRiskForDiveCenter(
    List<String> mediaIds, {
    required String centerId,
  }) async {
    if (mediaIds.isEmpty) return {};
    final split = await (_diveCenterMedia ?? DiveCenterMediaRepository())
        .partitionForDiveCenterUnlink(mediaIds, centerId: centerId);
    if (split.deletable.isEmpty) return {};
    return repository.idsWithUserMetadata(split.deletable);
  }
}
