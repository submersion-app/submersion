import 'package:flutter/foundation.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/change_log/record_edit_label.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/media/data/repositories/media_color_adjustment_repository.dart';
import 'package:submersion/features/media/data/repositories/media_gear_repository.dart';
import 'package:submersion/features/media/data/repositories/media_diver_dismissal_repository.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/media/data/repositories/site_attachment_repository.dart';
import 'package:submersion/features/media/data/services/photo_record_reader.dart';
import 'package:submersion/features/media/data/services/species_tag_removal.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/domain/value_objects/attachment_details_edit.dart';
import 'package:submersion/features/media/domain/value_objects/photo_tag_edits.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';

/// Thrown by [PhotoEditSaveService.save] when the photo has been moved to
/// another dive since its sitting began: the sitting's time and its writes
/// to the dive were made for the other one, so it can never be saved.
class PhotoMovedError extends StateError {
  PhotoMovedError(String mediaId)
    : super('Media $mediaId moved to another dive');
}

/// Thrown by [PhotoEditSaveService.save] when the photo no longer exists:
/// deleted, on another device or by a sync, since its sitting began.
class PhotoGoneError extends StateError {
  PhotoGoneError(String mediaId) : super('Media $mediaId no longer exists');
}

/// Saves one editing sitting on a photo or video (issue #4527).
///
/// As `DiveEditSaveService` does for a dive: the diver's changes are applied
/// to the photo as it is stored at the moment of saving, so a value changed
/// underneath meanwhile on something the diver never touched is not written
/// back; everything is written in one database transaction, so a failure
/// leaves nothing half saved; and in one change log operation, so the
/// sitting is one History entry that reverts as a unit. A dive photo's rows
/// belong to its dive in the change log, so the entry sits in the dive's
/// History.
class PhotoEditSaveService {
  PhotoEditSaveService({
    required PhotoRecordReader reader,
    required SpeciesTaggingService tagging,
    required MediaPeopleRepository people,
    required MediaRepository media,
    required MediaColorAdjustmentRepository colors,
    required SiteAttachmentRepository attachments,
    required DiveRepository dives,
    required TagLinkRepository tags,
    MediaGearRepository? gear,
    MediaIdentificationRepository? identifications,
    MediaDiverDismissalRepository? dismissals,
  }) : _tags = tags,
       _identifications = identifications ?? MediaIdentificationRepository(),
       _gear = gear ?? MediaGearRepository(),
       _dismissals = dismissals ?? MediaDiverDismissalRepository(),
       _reader = reader,
       _tagging = tagging,
       _people = people,
       _media = media,
       _colors = colors,
       _attachments = attachments,
       _dives = dives;

  final PhotoRecordReader _reader;
  final SpeciesTaggingService _tagging;
  final MediaPeopleRepository _people;
  final MediaRepository _media;
  final MediaColorAdjustmentRepository _colors;
  final SiteAttachmentRepository _attachments;
  final DiveRepository _dives;
  final TagLinkRepository _tags;
  final MediaGearRepository _gear;
  final MediaIdentificationRepository _identifications;
  final MediaDiverDismissalRepository _dismissals;

  AppDatabase get _db => DatabaseService.instance.database;

  /// Applies [apply] to the photo as stored now and writes what differs,
  /// then [alsoWrite], the sitting's writes to other records (a buddy added
  /// to the dive, the colour applied to the dive's other photos).
  ///
  /// [changedCardIds] names what the sitting changed, for its History label.
  /// Returns the photo before and after, or null when nothing differed and
  /// [alsoWrite] is not a change in its own right ([alsoWriteIsAChange]).
  /// Throws [PhotoGoneError] when the photo no longer exists. [diverId] scopes
  /// the people tags read, as the viewer's are.
  ///
  /// [diveAtStart] is the dive the photo was on when the sitting began.
  /// When the photo has since been moved to another dive, the save is
  /// refused with a [PhotoMovedError].
  ///
  /// [siteAtStart] is the site a site attachment's sitting began on (issue
  /// #4527, phase 2). One unlinked from that site since, and kept for a
  /// dive, is no longer the site's: the save is refused with a
  /// [PhotoGoneError], as for a deleted one, and nothing is written.
  ///
  /// [equipmentAtStart] is the gear item a gear photo's sitting began on,
  /// where the viewer's Unlink unlinks from it (issue #5126). One moved to
  /// another item since is no longer this one's: refused the same way.
  ///
  /// [diveCenterAtStart] is the dive center a center photo's sitting began
  /// on, where the viewer's Unlink unlinks from it (issue #1744): refused
  /// the same way once the photo is another center's, or no center's.
  Future<({PhotoRecord before, PhotoRecord after})?> save({
    required String mediaId,
    required String? diverId,
    required PhotoRecord Function(PhotoRecord stored) apply,
    required Iterable<String> changedCardIds,
    Future<void> Function()? alsoWrite,
    bool alsoWriteIsAChange = false,
    ({String? id})? diveAtStart,
    String? siteAtStart,
    String? equipmentAtStart,
    String? diveCenterAtStart,
  }) {
    // The scope goes outside the transaction it covers, as its own contract
    // requires. An operation that ends with no events is removed when the
    // log settles, so returning early below leaves nothing behind.
    return ChangeLogScope.run(
      DatabaseService.instance.databaseOrNull,
      source: ChangeLogSource.manual,
      // Not pinned to the photo (no id): a pinned sitting is filed under the
      // record it names, which would take a dive photo's entry out of its
      // dive's History. Every row a photo's sitting writes roots to the
      // photo's dive, or to the photo when it has none, so the entry is one
      // all the same.
      label: RecordEditLabel.encode(
        table: 'media',
        id: '',
        cardIds: changedCardIds,
      ),
      body: () => _db.transaction(() async {
        final stored = await _reader.read(mediaId, diverId: diverId);
        // Still on the record the sitting began on (issue #5272: a photo
        // can be on several, so not "the first link is that record").
        bool lost(MediaOwnerKind kind, String? id) =>
            id != null && !stored!.item.owners.has(MediaOwnerRef(kind, id));
        if (stored == null ||
            lost(MediaOwnerKind.site, siteAtStart) ||
            lost(MediaOwnerKind.equipment, equipmentAtStart) ||
            lost(MediaOwnerKind.diveCenter, diveCenterAtStart)) {
          throw PhotoGoneError(mediaId);
        }
        if (lost(MediaOwnerKind.dive, diveAtStart?.id)) {
          throw PhotoMovedError(mediaId);
        }
        final merged = apply(stored);
        if (merged == stored) {
          if (!alsoWriteIsAChange || alsoWrite == null) return null;
          await alsoWrite();
          return (before: stored, after: stored);
        }
        await _write(stored, merged);
        await alsoWrite?.call();
        return (before: stored, after: merged);
      }),
    );
  }

  Future<void> _write(PhotoRecord before, PhotoRecord after) async {
    final id = after.item.id;
    await _writeSpecies(id, before, after);
    await _writePeople(id, before, after);
    await _writeDiverDismissals(id, before, after);
    final pin = after.item.manualElapsedSeconds;
    if (pin != before.item.manualElapsedSeconds) {
      await _media.setManualElapsedSeconds(id, pin);
    }
    final color = after.item.colorAdjustment;
    if (color != before.item.colorAdjustment) {
      await _colors.setColorAdjustment(id, color);
    }
    final details = diffAttachmentDetails(
      before.item,
      category: after.item.siteCategory,
      displaySize: after.item.displaySizeOverride,
    );
    if (!details.isEmpty) {
      await _attachments.setAttachmentDetails(id, details);
    }
    final tagIds = [for (final tag in after.tags) tag.id];
    if (!setEquals(tagIds.toSet(), {for (final t in before.tags) t.id})) {
      await _tags.replaceTags(id, tagIds);
    }
    if (!setEquals(after.gearIds.toSet(), before.gearIds.toSet())) {
      await _gear.replaceGear(id, after.gearIds);
    }
    await _writeOwners(id, before, after);
    final diveId = after.item.diveId;
    final shift = after.diveShiftSeconds;
    if (diveId != null && shift != null && shift != before.diveShiftSeconds) {
      await _dives.setMediaTimeOffsetSeconds(diveId, shift);
    }
  }

  /// The records the sitting attached the photo to and took it off (issue
  /// #5272), against the owners stored now: a link made elsewhere since
  /// the sitting began is kept. A dive left takes that dive's depth and
  /// time with it.
  Future<void> _writeOwners(
    String id,
    PhotoRecord before,
    PhotoRecord after,
  ) async {
    final had = before.item.owners.refs.toSet();
    final has = after.item.owners.refs.toSet();
    if (setEquals(had, has)) return;
    final links = MediaOwnerLinkRepository();
    for (final owner in had.difference(has)) {
      if (owner.kind == MediaOwnerKind.dive) {
        await _media.unlinkFromDive([id], owner.id, notify: false);
      } else {
        await links.unlink(id, owner, notify: false);
      }
    }
    for (final owner in after.item.owners.refs) {
      if (!had.contains(owner)) {
        await links.link(id, owner, notify: false);
      }
    }
  }

  /// The tag edits as one transaction: a failure part way leaves the
  /// photo's tags and sightings as they were. A species the app created
  /// that a removal or change frees goes only once every step is written:
  /// a later change may give it to another tag (issue #5884).
  Future<void> _writeSpecies(
    String id,
    PhotoRecord before,
    PhotoRecord after,
  ) => _tagging.inTransaction(
    () => SpeciesTagRemoval.deferringSpeciesRemovals(
      () => _writeSpeciesSteps(id, before, after),
    ),
  );

  Future<void> _writeSpeciesSteps(
    String id,
    PhotoRecord before,
    PhotoRecord after,
  ) async {
    final had = {for (final chip in before.species) chip.speciesId: chip};
    // A tag the sitting changed to another species is rewritten in place
    // (issue #5884): one edit on the same row, not a removal and a new tag.
    // Two stored tags changed to one species share the chip; Save then
    // merges them, as it merges a change onto a species the photo keeps.
    final renamed = {
      for (final chip in after.species)
        for (final from in chip.changedFromAll)
          if (had.containsKey(from)) from: chip,
    };
    final has = {
      for (final chip in after.species)
        if (!renamed.containsValue(chip)) chip.speciesId: chip,
    };
    // A tag the change merges into is kept; any other tag the sitting no
    // longer has is removed first, even when another tag is changed to its
    // species, so that change renames in place.
    final merged = {
      for (final chip in renamed.values)
        if (chip.mergesStored) chip.speciesId,
    };
    for (final speciesId in had.keys.toSet().difference(has.keys.toSet())) {
      if (renamed.containsKey(speciesId) || merged.contains(speciesId)) {
        continue;
      }
      // A removed tag takes what was created for it: the sighting it logged
      // (issue #5845), and a species the app created for an unconfirmed
      // tag (issue #4727).
      await _tagging.untagPhoto(mediaId: id, speciesId: speciesId);
    }
    await _tagging.changeTagSpeciesAll(
      mediaId: id,
      renames: {for (final e in renamed.entries) e.key: e.value.speciesId},
    );
    // The animals accepted as the old species are the new one's, so the
    // label on the photo names it (issue #5884).
    await _identifications.renameDecided(id, {
      for (final e in renamed.entries) e.key: e.value.speciesId,
    });
    for (final MapEntry(key: from, value: chip) in renamed.entries) {
      if (!chip.unconfirmed && (had[from]?.unconfirmed ?? false)) {
        await _tagging.confirmTag(mediaId: id, speciesId: chip.speciesId);
      }
    }
    for (final MapEntry(key: speciesId, value: chip) in has.entries) {
      // A species whose stored tag was renamed away is a new tag here.
      if (renamed.containsKey(speciesId)) continue;
      if (!chip.unconfirmed && (had[speciesId]?.unconfirmed ?? false)) {
        await _tagging.confirmTag(mediaId: id, speciesId: speciesId);
      }
    }
    // A tag on a dive photo adds the dive's sighting when none exists. A
    // species the photo had counts as new when its tag changed away, as
    // when another tag the sitting added was changed to it.
    final tagged = {for (final chip in renamed.values) chip.speciesId};
    for (final speciesId in has.keys) {
      if (had.containsKey(speciesId) && !renamed.containsKey(speciesId)) {
        continue;
      }
      if (tagged.contains(speciesId)) continue;
      await _tagging.tagPhoto(mediaId: id, speciesId: speciesId);
    }
  }

  /// The dismissals the sitting held (issue #5887), under the ids it gave
  /// them; one the store holds already is not written again.
  Future<void> _writeDiverDismissals(
    String id,
    PhotoRecord before,
    PhotoRecord after,
  ) async {
    final had = {for (final d in before.diverDismissals) d.id};
    for (final d in after.diverDismissals) {
      if (!had.contains(d.id)) {
        await _dismissals.add(
          id,
          d.box,
          id: d.id,
          videoPosition: d.videoPosition,
        );
      }
    }
  }

  Future<void> _writePeople(
    String id,
    PhotoRecord before,
    PhotoRecord after,
  ) async {
    final had = {for (final chip in before.people) chip.tag.id: chip.tag};
    final kept = {for (final chip in after.people) chip.tag.id};
    for (final tagId in had.keys) {
      if (!kept.contains(tagId)) await _people.removeTag(tagId);
    }
    for (final chip in after.people) {
      final tag = chip.tag;
      final stored = had[tag.id];
      if (stored == null) {
        // Made in the sitting under a local id: the repository gives it its
        // own, and keeps one tag per person as it always does.
        await _people.addTag(
          mediaId: id,
          buddyId: tag.buddyId,
          diverId: tag.diverId,
          box: tag.box,
          videoPosition: tag.videoPosition,
        );
      } else if (!samePersonTag(stored, tag)) {
        await _people.updateTag(tag);
      }
    }
  }
}
