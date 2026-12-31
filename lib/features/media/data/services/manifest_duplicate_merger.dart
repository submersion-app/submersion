import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/equipment/data/repositories/gear_photo_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/data/repositories/media_color_adjustment_repository.dart';
import 'package:submersion/features/media/data/repositories/media_gear_repository.dart';
import 'package:submersion/features/media/data/repositories/media_diver_dismissal_repository.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';
import 'package:submersion/features/species_id/domain/services/diver_rules.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/manifest_duplicate_merge.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';
import 'package:submersion/features/media/data/services/synology_cross_album.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart'
    show isNamed;
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart'
    show TagScope;
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:uuid/uuid.dart';

/// The id of the species tag a merge carries onto [twinId] (issue #5404).
///
/// Every polling device runs the same merge, so the tag it writes has to be
/// the same row on each: sync then upserts one tag instead of keeping one per
/// device. The name string is frozen.
String mergedSpeciesTagId(String twinId, String speciesId) => const Uuid().v5(
  Namespace.url.value,
  'submersion:merged-species-tag:$twinId:$speciesId',
);

/// The id of the person tag a merge carries onto [twinId] (issue #5404), the
/// same on every polling device as [mergedSpeciesTagId] is: one per person
/// and, on a video, per moment ([positionMs]). [person] is the buddy's id,
/// or `diver:` and the diver's. The name string is frozen.
String mergedPersonTagId(String twinId, String person, int? positionMs) =>
    const Uuid().v5(
      Namespace.url.value,
      'submersion:merged-person-tag:$twinId:$person:${positionMs ?? '-'}',
    );

/// The id of the diver dismissal a merge carries onto [twinId] (issue
/// #5887), the same on every polling device as [mergedSpeciesTagId] is:
/// one per dismissal of the missing row ([dismissalId]). The name string
/// is frozen.
String mergedDismissalId(String twinId, String dismissalId) => const Uuid().v5(
  Namespace.url.value,
  'submersion:merged-diver-dismissal:$twinId:$dismissalId',
);

/// The id of the sighting a merge logs for [speciesId] on [diveId] (issue
/// #5404), when a confirmed tag moves to a dive without one: the same on
/// every polling device as [mergedSpeciesTagId] is, so sync keeps one
/// sighting. The name string is frozen.
String mergedSightingId(String diveId, String speciesId) => const Uuid().v5(
  Namespace.url.value,
  'submersion:merged-sighting:$diveId:$speciesId',
);

/// Merges rows an earlier poll duplicated (issue #5404): what the diver
/// gave the missing row goes to its active twin, and the missing row is
/// removed as Unlink removes it, all as one History entry.
///
/// The twin keeps its dive: it follows the corrected capture time. Carried
/// over, never overwriting what the twin has:
/// - species tags (a confirmed one confirms the twin's app tag), linked to
///   the missing row's sighting only when both rows are on the same dive; a
///   confirmed tag otherwise links the twin dive's sighting, as tagging by
///   hand does, and what an app tag created on another dive goes as
///   dismissing it would take it;
/// - people (a box only fills a tag of the twin's without one), the
///   divers the diver asked not to be asked about, tags and gear;
/// - caption when the twin has none, favourite when either is, and the
///   moment set on the profile when both rows are on the same dive;
/// - the colours the diver adjusted, when the twin has none of its own;
/// - the site and gear item the row stands for, when the twin has none,
///   and the species, gear, dive, site and trip covers naming it;
/// - species ID decisions, onto the twin's identification of the same
///   animal (boxes overlapping) that the diver has not decided: a rejection
///   or another name also takes the app's tag of that species from the
///   twin, as dismissing it on Species to review does, so nothing is
///   answered twice.
///
/// Each pair is read again and merged in its own transaction: one that
/// changed since the poll read it merges as it is now, and one that fails
/// leaves both rows as they were.
class ManifestDuplicateMerger {
  ManifestDuplicateMerger({
    required Future<void> Function(List<String> mediaIds) unlink,
    Future<void> Function()? afterCommit,
    Future<void> Function(String mediaId, String speciesId)? rejectAppTag,
    Future<String> Function(String diveId, String speciesId, String newId)?
    sightingFor,
    Future<void> Function(String mediaId, List<String> identificationIds)?
    promoteCrops,
    MediaRepository? media,
    MediaSpeciesRepository? species,
    MediaPeopleRepository? people,
    MediaDiverDismissalRepository? dismissals,
    TagLinkRepository? tags,
    MediaGearRepository? gear,
    MediaIdentificationRepository? identifications,
    SpeciesCoverRepository? speciesCovers,
    GearPhotoRepository? gearPhotos,
    CoverPhotoRepository? coverPhotos,
    MediaColorAdjustmentRepository? colors,
    AppDatabase? Function()? database,
  }) : _unlink = unlink,
       _afterCommit = afterCommit,
       _rejectAppTagWith = rejectAppTag,
       _sightingForWith = sightingFor,
       _promoteCrops = promoteCrops,
       _media = media ?? MediaRepository(),
       _species = species ?? MediaSpeciesRepository(),
       _people = people ?? MediaPeopleRepository(),
       _dismissals = dismissals ?? MediaDiverDismissalRepository(),
       _tags = tags ?? TagLinkRepository(TagScope.media),
       _gear = gear ?? MediaGearRepository(),
       _identifications = identifications ?? MediaIdentificationRepository(),
       _speciesCovers = speciesCovers ?? SpeciesCoverRepository(),
       _gearPhotos = gearPhotos ?? GearPhotoRepository(),
       _coverPhotos = coverPhotos ?? CoverPhotoRepository(),
       _colors = colors ?? MediaColorAdjustmentRepository(),
       _database = database ?? (() => DatabaseService.instance.databaseOrNull);

  /// How much two boxes must overlap to be the same animal. Both rows were
  /// analysed from the same photo, so the same animal's boxes nearly match.
  static const sameAnimalOverlap = 0.5;

  /// Removes the missing rows inside a pair's transaction, so it must be a
  /// delete that can still roll back and never waits on work writing
  /// outside it (a held delete, as a dive's sitting uses).
  final Future<void> Function(List<String> mediaIds) _unlink;

  /// Runs once the merges have committed, when any row was removed: lets
  /// the media store take what the held deletes queued.
  final Future<void> Function()? _afterCommit;

  /// Removes the app's tag of a species, with what it created, as
  /// dismissing it on Species to review does. Null uses [_tagging].
  final Future<void> Function(String mediaId, String speciesId)?
  _rejectAppTagWith;

  /// The sighting of a species on a dive, logged when the dive has none,
  /// as tagging by hand links one. Null uses [_tagging].
  final Future<String> Function(String diveId, String speciesId, String newId)?
  _sightingForWith;

  /// Moves the crops of identifications named now into the logbook, so
  /// they sync (issue #4876). Null moves none.
  final Future<void> Function(String mediaId, List<String> identificationIds)?
  _promoteCrops;
  final MediaRepository _media;
  final MediaSpeciesRepository _species;
  final MediaPeopleRepository _people;
  final MediaDiverDismissalRepository _dismissals;
  final TagLinkRepository _tags;
  final MediaGearRepository _gear;
  final MediaIdentificationRepository _identifications;
  final SpeciesCoverRepository _speciesCovers;
  final GearPhotoRepository _gearPhotos;
  final CoverPhotoRepository _coverPhotos;
  final MediaColorAdjustmentRepository _colors;
  final AppDatabase? Function() _database;

  late final _tagging = SpeciesTaggingService(
    tags: _species,
    media: _media,
    species: SpeciesRepository(),
  );

  final _log = LoggerService.forClass(ManifestDuplicateMerger);

  Future<void> _rejectAppTag(String mediaId, String speciesId) {
    final reject = _rejectAppTagWith;
    if (reject != null) return reject(mediaId, speciesId);
    return _tagging.rejectTag(mediaId: mediaId, speciesId: speciesId);
  }

  /// The sighting [diveId] has for [speciesId], or one logged now under
  /// [mergedSightingId], so every polling device logs the same one.
  Future<String> _sightingFor(String diveId, String speciesId) {
    final newId = mergedSightingId(diveId, speciesId);
    final find = _sightingForWith;
    if (find != null) return find(diveId, speciesId, newId);
    return _tagging.sightingIdFor(diveId, speciesId, newId: newId);
  }

  /// Merges [pairs]; how many missing rows were removed. A pair that fails
  /// to carry over keeps both rows as they were, so nothing the diver gave
  /// it is lost; the next poll tries again.
  Future<int> merge(List<ManifestDuplicate> pairs) => _mergeAll([
    for (final p in pairs)
      (missing: p.missing, twin: p.twin, keeperMoves: false),
  ], crossAlbum: false);

  /// Merges copies of one photo that two albums of a Synology NAS hold
  /// (issue #5983): each pair's `missing` is the copy, active or not, and
  /// `twin` the row that keeps the photo. Carried over as [merge] carries
  /// it, with every record the copy is on, since both show the photo where
  /// the diver put it. A keeper whose pair says so then takes the copy's
  /// place in its album. How many copies were removed.
  Future<int> mergeAcrossAlbums(List<CrossAlbumCopy> pairs) =>
      _mergeAll(pairs, crossAlbum: true);

  Future<int> _mergeAll(
    List<CrossAlbumCopy> pairs, {
    required bool crossAlbum,
  }) async {
    if (pairs.isEmpty) return 0;
    final db = _database();
    final named = <String, List<String>>{};
    final merged = await ChangeLogScope.automatic(
      db,
      label: ChangeLogLabels.mediaRepair,
      body: () async {
        var count = 0;
        for (final pair in pairs) {
          try {
            Future<List<String>?> work() =>
                _mergePair(db, pair, crossAlbum: crossAlbum);
            final promote = db == null
                ? await work()
                : await db.transaction(work);
            if (promote == null) continue;
            count++;
            // One keeper can take several copies (three albums on one
            // dive): every pair's crops are moved, not only the last's.
            if (promote.isNotEmpty) {
              (named[pair.twin.id] ??= []).addAll(promote);
            }
          } on Object catch (e, stack) {
            _log.warning(
              'Could not merge ${pair.missing.id} into ${pair.twin.id}',
              error: e,
              stackTrace: stack,
            );
          }
        }
        return count;
      },
    );
    final afterCommit = _afterCommit;
    if (afterCommit != null && merged > 0) {
      try {
        await afterCommit();
      } on Object catch (e) {
        _log.debug('Could not drain the merged rows\' deletes', error: e);
      }
    }
    // Files, so only once the rows they belong to are written for good.
    final promote = _promoteCrops;
    if (promote != null) {
      for (final entry in named.entries) {
        try {
          await promote(entry.key, entry.value);
        } on Object catch (e) {
          _log.debug('Could not move the crops of ${entry.key}', error: e);
        }
      }
    }
    return merged;
  }

  /// Merges one pair as its rows are now; the twin's identifications whose
  /// crops are to move, or null when the pair is no longer one (the missing
  /// row went or came back, the twin went missing too, or either row moved
  /// to another subscription or item).
  ///
  /// A cross-album pair ([crossAlbum]) is still one while both rows name the
  /// same NAS item from different albums and the keeper is active; the copy
  /// may be active too.
  Future<List<String>?> _mergePair(
    AppDatabase? db,
    CrossAlbumCopy pair, {
    required bool crossAlbum,
  }) async {
    final missing = await _media.getMediaById(pair.missing.id);
    final twin = await _media.getMediaById(pair.twin.id);
    if (missing == null || twin == null) return null;
    if (crossAlbum) {
      if (!stillSynologyCrossAlbumCopy(missing, twin)) return null;
      // The keeper needs the copy to be alive to take its place.
      if (pair.keeperMoves && missing.isOrphaned) return null;
    } else {
      if (!missing.isOrphaned || twin.isOrphaned) return null;
      if (!stillManifestDuplicate(
        missing,
        twin,
        subscriptionId: pair.missing.subscriptionId,
      )) {
        return null;
      }
    }
    final sameDive = missing.diveId != null && missing.diveId == twin.diveId;

    await _carrySpeciesTags(missing, twin, sameDive: sameDive);
    if (db != null) await _carryPeople(db, missing, twin);
    await _carryDismissals(missing, twin);

    final tagIds = (await _tags.getTagIdsByItem([missing.id]))[missing.id];
    if (tagIds != null && tagIds.isNotEmpty) {
      await _tags.addTags([twin.id], tagIds);
    }
    final gearIds = await _gear.gearIdsFor(missing.id);
    if (gearIds.isNotEmpty) await _gear.addGear([twin.id], gearIds);

    await _carryDetails(missing, twin, sameDive: sameDive);
    if (crossAlbum) await _carryOwners(missing, twin);
    if (twin.colorAdjustment == null && missing.colorAdjustment != null) {
      await _colors.setColorAdjustment(twin.id, missing.colorAdjustment);
    }
    final named = await _carryDecisions(missing.id, twin.id);
    if (db != null) await _carryCovers(db, missing, twin);
    await _unlink([missing.id]);
    if (pair.keeperMoves) await _takePlaceOf(missing, twin);
    return named;
  }

  /// Every record [copy] is on that [keeper] is not: a second dive, a site,
  /// a gear item or a dive center (issue #5272).
  Future<void> _carryOwners(MediaItem copy, MediaItem keeper) async {
    final links = MediaOwnerLinkRepository();
    for (final owner in copy.owners.refs) {
      if (keeper.owners.has(owner)) continue;
      // A trip shows only what is on none of its dives, and a pair always
      // is on one.
      if (owner.kind == MediaOwnerKind.trip) continue;
      await links.link(keeper.id, owner, notify: false);
    }
  }

  /// Puts [keeper] where [copy] was: its album, entry key and file. Run
  /// once the copy is gone, since the unique (subscription, entry key)
  /// index allows one row there. The capture time stays the keeper's: the
  /// album's next poll corrects it, with the dive it belongs on.
  Future<void> _takePlaceOf(MediaItem copy, MediaItem keeper) async {
    final subscriptionId = copy.subscriptionId;
    final entryKey = copy.entryKey;
    if (subscriptionId == null || entryKey == null) {
      throw StateError('${copy.id} has no place in an album to take');
    }
    await _media.adoptManifestEntries({keeper.id: entryKey}, subscriptionId);
    await _media.updateManifestFields(
      keeper,
      keeper.copyWith(
        url: copy.url,
        width: copy.width ?? keeper.width,
        height: copy.height ?? keeper.height,
        durationSeconds: copy.durationSeconds ?? keeper.durationSeconds,
      ),
    );
  }

  Future<void> _carrySpeciesTags(
    MediaItem missing,
    MediaItem twin, {
    required bool sameDive,
  }) async {
    for (final tag in await _species.getTagsForMedia(missing.id)) {
      await _carrySpeciesTag(tag, missing, twin, sameDive: sameDive);
      // On another dive, the sighting the app's tag created there no longer
      // has this photo: it goes as dismissing the tag would take it, unless
      // something else uses it.
      if (!sameDive &&
          tag.unconfirmed &&
          tag.createdSighting &&
          tag.sightingId != null) {
        await _rejectAppTag(missing.id, tag.speciesId);
      }
    }
  }

  Future<void> _carrySpeciesTag(
    MediaSpeciesTag tag,
    MediaItem missing,
    MediaItem twin, {
    required bool sameDive,
  }) async {
    final had = await _species.findTag(twin.id, tag.speciesId);
    // The sighting link means something only on the dive it was made on.
    final carried = sameDive ? tag.sightingId : null;
    // A tag the diver confirmed links its dive's sighting, as one tagged by
    // hand does: the twin's own, the missing row's on the same dive, or the
    // one the twin's dive has or logs now. [logged] says the merge logged
    // it for this tag (issue #5845): only a sighting logged here carries
    // the merge's id, so finding that id back means it was.
    Future<({String? id, bool logged})> confirmedLink() async {
      final link = had?.sightingId ?? carried;
      final diveId = twin.diveId;
      if (link != null || diveId == null) return (id: link, logged: false);
      final id = await _sightingFor(diveId, tag.speciesId);
      return (id: id, logged: id == mergedSightingId(diveId, tag.speciesId));
    }

    if (had == null) {
      final link = tag.unconfirmed
          ? (id: carried, logged: false)
          : await confirmedLink();
      await _species.addTag(
        id: mergedSpeciesTagId(twin.id, tag.speciesId),
        mediaId: twin.id,
        speciesId: tag.speciesId,
        sightingId: link.id,
        unconfirmed: tag.unconfirmed,
        createdSighting:
            link.logged || (carried != null && tag.createdSighting),
        createdSpecies: tag.createdSpecies,
      );
      return;
    }
    // The twin's own link stays; the missing row's fills one it lacks.
    final linked = had.sightingId ?? carried;
    // The missing row's "created the sighting" mark goes with a link it
    // hands the twin (issue #5845), so removing the twin's tag takes it.
    final carriesMark = carried != null && tag.createdSighting;
    if (had.unconfirmed && !tag.unconfirmed) {
      final link = had.sightingId == null ? await confirmedLink() : null;
      await _species.confirmTag(
        mediaId: twin.id,
        speciesId: tag.speciesId,
        sightingId: link?.id,
        createdSighting:
            (link?.logged ?? false) || (carriesMark && link?.id == carried),
      );
      return;
    }
    if (had.sightingId == null && carried != null) {
      await _species.setTagSighting(
        mediaId: twin.id,
        speciesId: tag.speciesId,
        sightingId: carried,
        createdSighting: carriesMark,
      );
    }
    if (had.unconfirmed && tag.unconfirmed) {
      // Both are the app's: what the missing row's tag created goes with
      // the twin's, so rejecting it there takes that too.
      await _species.handOverCreatedMarks(
        had.id,
        // The sighting's mark only to a tag of that same sighting.
        sighting:
            tag.createdSighting &&
            tag.sightingId != null &&
            linked == tag.sightingId,
        species: tag.createdSpecies,
      );
    }
  }

  /// The missing row's people, by the rule every writer keeps
  /// ([isDuplicatePersonTag]): a person or moment the twin lacks is added,
  /// and a box fills a matching tag of the twin's that has none. A tag of
  /// the twin's with a box keeps it.
  Future<void> _carryPeople(
    AppDatabase db,
    MediaItem missing,
    MediaItem twin,
  ) async {
    final people = await (db.select(
      db.mediaPeople,
    )..where((p) => p.mediaId.equals(missing.id))).get();
    if (people.isEmpty) return;
    final isVideo = twin.mediaType == MediaType.video;
    final onTwin = await (db.select(
      db.mediaPeople,
    )..where((p) => p.mediaId.equals(twin.id))).get();
    for (final p in people) {
      final box = _boxOf(p);
      final same = [
        for (final t in onTwin)
          if (_personOf(t) == _personOf(p) &&
              isDuplicatePersonTag(
                isVideo: isVideo,
                aPositionMs: t.videoPositionMs,
                aHasBox: _boxOf(t) != null,
                bPositionMs: p.videoPositionMs,
                bHasBox: box != null,
              ))
            t,
      ];
      if (same.any((t) => _boxOf(t) != null || box == null)) continue;
      // Either the twin lacks this person or moment, or its tag has no box
      // for this one to fill: the repository's own rules move it there.
      await _people.addTag(
        id: mergedPersonTagId(twin.id, _personOf(p), p.videoPositionMs),
        mediaId: twin.id,
        buddyId: p.buddyId,
        diverId: p.diverId,
        box: box,
        videoPosition: isVideo && p.videoPositionMs != null
            ? Duration(milliseconds: p.videoPositionMs!)
            : null,
      );
    }
  }

  /// The missing row's diver dismissals that match none of the twin's
  /// by overlap, as a device matches its own marks to them.
  Future<void> _carryDismissals(MediaItem missing, MediaItem twin) async {
    final carried = await _dismissals.forMedia(missing.id);
    if (carried.isEmpty) return;
    final onTwin = [for (final d in await _dismissals.forMedia(twin.id)) d.box];
    for (final d in carried) {
      if (onTwin.any((b) => b.iou(d.box) >= diverMatchOverlap)) continue;
      await _dismissals.add(
        twin.id,
        d.box,
        id: mergedDismissalId(twin.id, d.id),
      );
      onTwin.add(d.box);
    }
  }

  static String _personOf(MediaPeopleData p) =>
      p.buddyId ?? 'diver:${p.diverId}';

  static FaceBox? _boxOf(MediaPeopleData p) {
    final x = p.bboxX;
    final y = p.bboxY;
    final w = p.bboxWidth;
    final h = p.bboxHeight;
    if (x == null || y == null || w == null || h == null) return null;
    return FaceBox(x: x, y: y, width: w, height: h);
  }

  /// Caption, favourite and the profile moment, decided on both rows as
  /// they are now.
  Future<void> _carryDetails(
    MediaItem missing,
    MediaItem twin, {
    required bool sameDive,
  }) async {
    final caption = missing.caption;
    final takeCaption =
        (twin.caption == null || twin.caption!.trim().isEmpty) &&
        caption != null &&
        caption.trim().isNotEmpty;
    final takeFavourite = missing.isFavorite && !twin.isFavorite;
    // A moment the diver set on the profile only means something on the
    // dive it was set on.
    final takeMoment =
        sameDive &&
        twin.manualElapsedSeconds == null &&
        missing.manualElapsedSeconds != null;
    // The site's gallery and the gear item the photo stands for.
    final takeSite = twin.siteId == null && missing.siteId != null;
    final takeGearItem =
        twin.equipmentId == null && missing.equipmentId != null;
    if (!takeCaption &&
        !takeFavourite &&
        !takeMoment &&
        !takeSite &&
        !takeGearItem) {
      return;
    }
    await _media.updateMedia(
      twin.copyWith(
        caption: takeCaption ? caption : twin.caption,
        isFavorite: twin.isFavorite || missing.isFavorite,
        manualElapsedSeconds: takeMoment
            ? missing.manualElapsedSeconds
            : twin.manualElapsedSeconds,
      ),
    );
    // Owners are links, which updateMedia leaves alone (issue #5272).
    final links = MediaOwnerLinkRepository();
    if (takeSite) {
      await links.link(
        twin.id,
        MediaOwnerRef(MediaOwnerKind.site, missing.siteId!),
        notify: false,
      );
    }
    if (takeGearItem) {
      await links.link(
        twin.id,
        MediaOwnerRef(MediaOwnerKind.equipment, missing.equipmentId!),
        notify: false,
      );
    }
  }

  /// The covers that name the missing row move to the twin: a species'
  /// cover with its crop on the twin's identification of the same animal
  /// (the whole photo when none matches), and a gear item's, dive's, site's
  /// or trip's cover when the twin can stand for it. Run after
  /// [_carryDetails] and [_carryOwners], which give the twin its records; a
  /// gear cover it cannot take is cleared with the row, as Unlink clears it.
  Future<void> _carryCovers(
    AppDatabase db,
    MediaItem missing,
    MediaItem twin,
  ) async {
    final covers = await (db.select(
      db.speciesCovers,
    )..where((c) => c.mediaId.equals(missing.id))).get();
    if (covers.isNotEmpty) {
      final fromRows = {
        for (final i in await _identifications.forMedia(missing.id)) i.id: i,
      };
      final twinRows = await _identifications.forMedia(twin.id);
      for (final cover in covers) {
        final from = fromRows[cover.identificationId];
        await _speciesCovers.setCover(
          diverId: cover.diverId,
          speciesId: cover.speciesId,
          mediaId: twin.id,
          identificationId: from == null
              ? null
              : _sameAnimal(from, twinRows)?.id,
        );
      }
    }
    final gearItems = await (db.select(
      db.equipment,
    )..where((e) => e.coverMediaId.equals(missing.id))).get();
    for (final item in gearItems) {
      try {
        await _gearPhotos.setCover(item.id, twin.id);
      } on ArgumentError catch (e) {
        _log.debug('The twin cannot stand for ${item.id}', error: e);
      }
    }
    for (final owner in CoverOwner.values) {
      for (final id in await _coverPhotos.ownersShowing(owner, missing.id)) {
        try {
          await _coverPhotos.setCover(owner, id, twin.id);
        } on ArgumentError catch (e) {
          _log.debug('The twin cannot stand for ${owner.name} $id', error: e);
        }
      }
    }
  }

  /// Of [among], the identification of the same animal as [of]: the one
  /// whose box overlaps it most, by at least [sameAnimalOverlap].
  static MediaIdentification? _sameAnimal(
    MediaIdentification of,
    Iterable<MediaIdentification> among,
  ) {
    MediaIdentification? match;
    var best = sameAnimalOverlap;
    for (final o in among) {
      final overlap = o.box.iou(of.box);
      if (overlap >= best) {
        best = overlap;
        match = o;
      }
    }
    return match;
  }

  /// Each decision on the missing row's identifications goes to the twin's
  /// identification of the same animal that the diver has not decided:
  /// one undecided, or one accepted only through the app's own tag. A
  /// rejection of a species the app tagged on the twin takes that tag, and
  /// every identification it accepted is rejected with it. Another name
  /// for an animal the app accepted takes the app's tag once nothing on the
  /// twin is still accepted as that species, as reconciling it would.
  /// Returns the twin's identifications named now, whose crops are to sync.
  Future<List<String>> _carryDecisions(String missingId, String twinId) async {
    final decided = [
      for (final i in await _identifications.forMedia(missingId))
        if (i.decision != IdentificationDecision.undecided) i,
    ];
    if (decided.isEmpty) return const [];
    final twinRows = await _identifications.forMedia(twinId);
    final appTagged = {
      for (final t in await _species.getTagsForMedia(twinId))
        if (t.unconfirmed) t.speciesId,
    };
    bool open(MediaIdentification i) =>
        i.decision == IdentificationDecision.undecided ||
        (i.decision == IdentificationDecision.accepted &&
            appTagged.contains(i.decidedSpeciesId));
    final candidates = [
      for (final i in twinRows)
        if (open(i)) i,
    ];
    final changed = <String, MediaIdentification>{};
    // The app's species the diver dismissed on the missing row, with when.
    final rejectedAt = <String, DateTime?>{};
    // The app's species the diver gave another name there.
    final renamed = <String>{};
    for (final d in decided) {
      final match = _sameAnimal(d, candidates);
      if (match == null) continue;
      if (match.decision == IdentificationDecision.accepted) {
        // The app accepted it through its tag: only the diver's word on
        // that animal overrides it, a dismissal of that same species or
        // another name for it.
        final species = match.decidedSpeciesId;
        if (species == null) continue;
        if (d.decision == IdentificationDecision.rejected &&
            d.decidedSpeciesId == species) {
          rejectedAt.putIfAbsent(species, () => d.decidedAt);
        } else if (d.decision == IdentificationDecision.accepted &&
            d.decidedSpeciesId != null &&
            d.decidedSpeciesId != species) {
          renamed.add(species);
        } else {
          continue;
        }
      }
      candidates.remove(match);
      changed[match.id] = match.copyWith(
        decision: d.decision,
        decidedSpeciesId: d.decidedSpeciesId,
        decidedAt: d.decidedAt,
      );
    }
    for (final MapEntry(key: species, value: at) in rejectedAt.entries) {
      await _rejectAppTag(twinId, species);
      // What the tag accepted goes with it, as reconciling the twin would.
      for (final i in twinRows) {
        if (changed.containsKey(i.id)) continue;
        if (i.decision == IdentificationDecision.accepted &&
            i.decidedSpeciesId == species) {
          changed[i.id] = i.copyWith(
            decision: IdentificationDecision.rejected,
            decidedAt: at,
          );
        }
      }
    }
    for (final species in renamed) {
      if (rejectedAt.containsKey(species)) continue;
      final stillAccepted = twinRows.any((i) {
        final now = changed[i.id] ?? i;
        return now.decision == IdentificationDecision.accepted &&
            now.decidedSpeciesId == species;
      });
      if (!stillAccepted) await _rejectAppTag(twinId, species);
    }
    if (changed.isEmpty) return const [];
    await _identifications.updateDecisions(changed.values.toList());
    return [
      for (final i in changed.values)
        if (isNamed(i)) i.id,
    ];
  }
}
