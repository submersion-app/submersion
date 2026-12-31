import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/sighting_species_changer.dart';
import 'package:submersion/features/media/data/services/species_tag_removal.dart';
import 'package:submersion/features/media/domain/services/app_tag_guards.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/sighting_timing.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';

/// What [SpeciesTaggingService.tagPhotos] managed to do.
class TagPhotosResult {
  final int tagged;

  /// Media id to failure message, for the photos that could not be tagged.
  final Map<String, String> failures;

  const TagPhotosResult({required this.tagged, this.failures = const {}});
}

/// Tags photos with species and keeps the dive log consistent while doing
/// it: a photo is evidence, so a tag on a dive photo adds the dive's
/// sighting of that species when none exists yet, and records that it did.
/// Untagging takes that sighting again when nothing else uses it and the
/// diver has not changed it (issue #5845); a sighting the diver logged
/// before tagging always stays.
class SpeciesTaggingService {
  final MediaSpeciesRepository _tags;
  final MediaRepository _media;
  final SpeciesRepository _species;
  final SpeciesTagRemoval _removal;
  final SightingSpeciesChanger _changer;

  SpeciesTaggingService({
    required MediaSpeciesRepository tags,
    required MediaRepository media,
    required SpeciesRepository species,
  }) : _tags = tags,
       _media = media,
       _species = species,
       _removal = SpeciesTagRemoval(tags: tags, species: species),
       _changer = SightingSpeciesChanger(species: species, tags: tags);

  /// Tags [mediaId] by hand. A tag the app applied there for the species
  /// becomes the diver's (issue #4727), with its sighting, whichever came
  /// first: the diver named the species.
  Future<MediaSpeciesTag> tagPhoto({
    required String mediaId,
    required String speciesId,
  }) async {
    final item = await _media.getMediaById(mediaId);
    if (item == null) {
      throw StateError('Media $mediaId does not exist');
    }
    final existing = await _tags.findTag(mediaId, speciesId);
    if (existing != null && existing.unconfirmed) {
      await confirmTag(mediaId: mediaId, speciesId: speciesId);
      return (await _tags.findTag(mediaId, speciesId)) ?? existing;
    }
    final diveId = await _sightingDive(item);
    // A site-only photo has no dive to log the sighting on.
    if (diveId == null) {
      return _tags.addTag(mediaId: mediaId, speciesId: speciesId);
    }
    final sighting = await _findOrLogSighting(diveId, speciesId);
    return _tags.addTag(
      mediaId: mediaId,
      speciesId: speciesId,
      sightingId: sighting.id,
      createdSighting: sighting.logged,
    );
  }

  /// [tagPhoto] over many photos; one failure never stops the rest.
  Future<TagPhotosResult> tagPhotos({
    required List<String> mediaIds,
    required String speciesId,
  }) async {
    var tagged = 0;
    final failures = <String, String>{};
    for (final mediaId in mediaIds) {
      try {
        await tagPhoto(mediaId: mediaId, speciesId: speciesId);
        tagged += 1;
      } catch (e) {
        failures[mediaId] = e.toString();
      }
    }
    return TagPhotosResult(tagged: tagged, failures: failures);
  }

  /// Changes the species of the tag of [fromSpeciesId] on [mediaId] to
  /// [toSpeciesId] (issue #5884). The tag row keeps its id, notes and
  /// confirmed state (see `MediaSpeciesRepository.changeTagSpecies`); a tag
  /// the photo already has of the new species absorbs it.
  ///
  /// On a dive photo the linked sighting follows. When the tag is the only
  /// one on the sighting, created it and the diver has not changed it, the
  /// sighting itself changes species (and merges into the dive's sighting of
  /// the new species if there is one). Otherwise the sighting stays and the
  /// tag links the dive's sighting of the new species: found, or logged now
  /// for a confirmed tag; for an app tag not yet confirmed, only found.
  /// Returns the tag as it is afterwards, or null when there was none.
  Future<MediaSpeciesTag?> changeTagSpecies({
    required String mediaId,
    required String fromSpeciesId,
    required String toSpeciesId,
  }) async {
    if (fromSpeciesId == toSpeciesId) return findTag(mediaId, fromSpeciesId);
    final tag = await _tags.findTag(mediaId, fromSpeciesId);
    if (tag == null) return null;

    final oldSightingId = tag.sightingId;
    if (oldSightingId != null && tag.createdSighting) {
      final sighting = await _species.getSightingById(oldSightingId);
      final holders = await _tags.tagsForSighting(oldSightingId);
      final onlyThisTag = holders.length == 1 && holders.first.id == tag.id;
      if (sighting != null &&
          onlyThisTag &&
          mayRemoveCreatedSighting(
            sighting: sighting,
            otherTagsPointingAtIt: 0,
          )) {
        // The photo viewer's Save renames the photo's accepted animals
        // once for all its changes (issue #5884).
        await _changer.change(
          oldSightingId,
          toSpeciesId,
          renameAccepted: false,
        );
        return await _tags.findTagById(tag.id) ??
            await _tags.findTag(mediaId, toSpeciesId);
      }
    }

    // The sighting stays where it is. Another tag of it takes over the
    // mark that it was created for a tag, as when a tag is removed.
    if (oldSightingId != null && tag.createdSighting) {
      final others = [
        for (final t in await _tags.tagsForSighting(oldSightingId))
          if (t.id != tag.id) t,
      ];
      if (others.isNotEmpty) {
        await _tags.handOverCreatedMarks(others.first.id, sighting: true);
      }
    }
    final item = await _media.getMediaById(mediaId);
    final diveId = item == null ? null : await _sightingDive(item);
    String? sightingId;
    var logged = false;
    if (diveId != null) {
      if (tag.unconfirmed) {
        sightingId = await _existingSightingId(diveId, toSpeciesId);
      } else {
        final found = await _findOrLogSighting(diveId, toSpeciesId);
        sightingId = found.id;
        logged = found.logged;
      }
    }
    final result = await _tags.changeTagSpecies(
      tagId: tag.id,
      speciesId: toSpeciesId,
      relink: true,
      sightingId: sightingId,
      createdSighting: logged,
    );
    // A species the app created for this tag goes with the change, as with
    // a removal, unless something else uses it.
    await _removal.releaseCreatedSpecies(tag);
    return result;
  }

  /// Gives several tags of [mediaId] their new species as one plan (issue
  /// #5884): [renames] maps the species each tag has to the species it ends
  /// with. A tag whose new species another tag is leaving waits for that
  /// tag, so a chain (B to C, A to B) keeps every tag; a ring of tags (a
  /// swap) exchanges their species, which merges nothing. Otherwise each
  /// goes through [changeTagSpecies]. Tags the plan names that the photo no
  /// longer has are skipped. A species the app created that a change frees
  /// goes only once every change is written, so a later change can still
  /// give it to another tag.
  Future<void> changeTagSpeciesAll({
    required String mediaId,
    required Map<String, String> renames,
  }) => inTransaction(
    () => SpeciesTagRemoval.deferringSpeciesRemovals(
      () => _changeTagSpeciesAll(mediaId, renames),
    ),
  );

  /// Runs [body] as one transaction (or inside the one already open), for a
  /// caller whose several species writes must happen whole or not at all.
  Future<T> inTransaction<T>(Future<T> Function() body) =>
      _tags.inTransaction(body);

  Future<void> _changeTagSpeciesAll(
    String mediaId,
    Map<String, String> renames,
  ) async {
    final pending = {...renames}..removeWhere((from, to) => from == to);
    while (pending.isNotEmpty) {
      // A change whose target no pending change is leaving.
      final free = pending.entries
          .where((e) => !pending.containsKey(e.value))
          .map((e) => e.key)
          .toList();
      if (free.isNotEmpty) {
        for (final from in free) {
          await changeTagSpecies(
            mediaId: mediaId,
            fromSpeciesId: from,
            toSpeciesId: pending.remove(from)!,
          );
        }
        continue;
      }
      // Only rings are left: follow one round.
      final ring = <String>[pending.keys.first];
      while (pending[ring.last] != ring.first) {
        final next = pending[ring.last]!;
        if (ring.contains(next)) {
          ring.removeRange(0, ring.indexOf(next));
          break;
        }
        ring.add(next);
      }
      final ids = <String>[];
      for (final species in ring) {
        final tag = await _tags.findTag(mediaId, species);
        if (tag != null) ids.add(tag.id);
      }
      if (ids.length == ring.length) {
        await _tags.rotateTagSpecies(ids);
        await _relinkRotated(mediaId, ids);
      }
      ring.forEach(pending.remove);
    }
  }

  /// After a ring of tags exchanged species, a tag that now has no sighting
  /// gets the one [changeTagSpecies] gives it: on a dive photo the dive's
  /// sighting of its species, found or, for a confirmed tag, logged now; an
  /// unconfirmed app tag only finds one.
  Future<void> _relinkRotated(String mediaId, List<String> tagIds) async {
    final item = await _media.getMediaById(mediaId);
    final diveId = item == null ? null : await _sightingDive(item);
    if (diveId == null) return;
    for (final id in tagIds) {
      final tag = await _tags.findTagById(id);
      if (tag == null || tag.sightingId != null) continue;
      final String? sightingId;
      var logged = false;
      if (tag.unconfirmed) {
        sightingId = await _existingSightingId(diveId, tag.speciesId);
      } else {
        final found = await _findOrLogSighting(diveId, tag.speciesId);
        sightingId = found.id;
        logged = found.logged;
      }
      if (sightingId == null) continue;
      await _tags.changeTagSpecies(
        tagId: tag.id,
        speciesId: tag.speciesId,
        relink: true,
        sightingId: sightingId,
        createdSighting: logged,
      );
    }
  }

  /// Removes a tag, with the sighting it logged (see [SpeciesTagRemoval]).
  /// The same as [rejectTag]: one rule for every tag.
  Future<void> untagPhoto({
    required String mediaId,
    required String speciesId,
  }) => rejectTag(mediaId: mediaId, speciesId: speciesId);

  /// The tag linking [mediaId] and [speciesId], or null.
  Future<MediaSpeciesTag?> findTag(String mediaId, String speciesId) =>
      _tags.findTag(mediaId, speciesId);

  /// Tags [mediaId] the way the app does on its own (issue #4727): marked
  /// unconfirmed. With [SightingTiming.onConfirm] the tag only links a
  /// sighting the diver already logged; with [SightingTiming.straightAway]
  /// it finds or creates one, recording whether it created it.
  /// [createdSpecies] says the app created the species for this tag. An
  /// existing tag of the species is left as it is.
  Future<MediaSpeciesTag> applyAppTag({
    required String mediaId,
    required String speciesId,
    required SightingTiming timing,
    required bool createdSpecies,
  }) async {
    final existing = await _tags.findTag(mediaId, speciesId);
    if (existing != null) return existing;
    final item = await _media.getMediaById(mediaId);
    if (item == null) {
      throw StateError('Media $mediaId does not exist');
    }
    final diveId = await _sightingDive(item);
    String? sightingId;
    var createdSighting = false;
    if (diveId != null) {
      final logged = await _existingSightingId(diveId, speciesId);
      if (logged != null) {
        sightingId = logged;
      } else if (timing == SightingTiming.straightAway) {
        sightingId = (await _species.addSighting(
          diveId: diveId,
          speciesId: speciesId,
        )).id;
        createdSighting = true;
      }
    }
    return _tags.addTag(
      mediaId: mediaId,
      speciesId: speciesId,
      sightingId: sightingId,
      unconfirmed: true,
      createdSighting: createdSighting,
      createdSpecies: createdSpecies,
    );
  }

  /// The dive a sighting from [item] goes on (issue #5272): on several
  /// dives, the one it was taken on; else its dive, or none.
  Future<String?> _sightingDive(MediaItem item) async =>
      item.owners.idsOf(MediaOwnerKind.dive).length > 1
      ? await MediaOwnerLinkRepository().diveTakenOn(item.id)
      : item.diveId;

  /// Makes a tag the app applied the diver's own. Like a hand tag, a
  /// confirmed tag on a dive photo has the dive's sighting, so one is found
  /// or created and linked when the tag has none; one created now is
  /// marked as the tag's. A hand tag is left alone.
  Future<void> confirmTag({
    required String mediaId,
    required String speciesId,
  }) async {
    final tag = await _tags.findTag(mediaId, speciesId);
    if (tag == null || !tag.unconfirmed) return;
    ({String id, bool logged})? sighting;
    if (tag.sightingId == null) {
      final item = await _media.getMediaById(mediaId);
      final diveId = item == null ? null : await _sightingDive(item);
      if (diveId != null) {
        sighting = await _findOrLogSighting(diveId, speciesId);
      }
    }
    await _tags.confirmTag(
      mediaId: mediaId,
      speciesId: speciesId,
      sightingId: sighting?.id,
      createdSighting: sighting?.logged ?? false,
    );
  }

  /// Removes a tag, by hand or the app's, confirmed or not, with what was
  /// created for it: the sighting it logged, and a species the app created
  /// for a tag still unconfirmed. See [SpeciesTagRemoval] for the guards.
  Future<void> rejectTag({
    required String mediaId,
    required String speciesId,
  }) => _removal.removeTag(mediaId: mediaId, speciesId: speciesId);

  /// What untagging [speciesIds] from [mediaId] would delete besides the
  /// tags, by table: see [SpeciesTagRemoval.reach].
  Future<Map<String, int>> untagReach(
    String mediaId,
    Iterable<String> speciesIds, {
    bool Function(MediaSpeciesTag tag)? leavesToo,
    bool Function(List<MediaSpeciesTag> holders)? countsHere,
  }) => _removal.reach(
    mediaId,
    speciesIds,
    leavesToo: leavesToo ?? (_) => false,
    countsHere: countsHere ?? (_) => true,
  );

  /// Moves [mediaIds] onto [diveId] (`MediaRepository.reassignMediaToDive`)
  /// and takes their species tags along (issue #5122), as one History entry
  /// labelled as a move.
  ///
  /// A confirmed or hand tag gets the new dive's sighting of its species,
  /// found or created (and marked as the tag's when created): the rule
  /// [tagPhoto] follows for a photo already on a dive. An unconfirmed tag
  /// the app applied links only to a sighting the diver logged on the new
  /// dive, else to none, so confirming it later creates one there.
  /// Sightings on the old dive stay: a move never removes a sighting.
  Future<void> moveMediaToDive(List<String> mediaIds, String diveId) async {
    if (mediaIds.isEmpty) return;
    await ChangeLogScope.bulk(
      DatabaseService.instance.databaseOrNull,
      label: ChangeLogLabels.moveMedia,
      body: () async {
        await _media.reassignMediaToDive(mediaIds, diveId);
        for (final mediaId in mediaIds) {
          for (final tag in await _tags.getTagsForMedia(mediaId)) {
            final sighting = tag.unconfirmed
                ? (
                    id: await _existingSightingId(diveId, tag.speciesId),
                    logged: false,
                  )
                : await _findOrLogSighting(diveId, tag.speciesId);
            await _tags.setTagSighting(
              mediaId: mediaId,
              speciesId: tag.speciesId,
              sightingId: sighting.id,
              createdSighting: sighting.logged,
            );
          }
        }
      },
    );
  }

  Future<String?> _existingSightingId(String diveId, String speciesId) async {
    final sightings = await _species.getSightingsForDive(diveId);
    for (final sighting in sightings) {
      if (sighting.speciesId == speciesId) return sighting.id;
    }
    return null;
  }

  /// The sighting of [speciesId] on [diveId], logged now when the dive has
  /// none: what a tag on a dive photo links, by hand or confirmed. [newId]
  /// is the id a sighting logged now gets, for a caller every device runs
  /// alike (a merge); otherwise a new one.
  Future<String> sightingIdFor(
    String diveId,
    String speciesId, {
    String? newId,
  }) async => (await _findOrLogSighting(diveId, speciesId, newId: newId)).id;

  /// [sightingIdFor], saying whether the sighting was [logged] now, so the
  /// tag that caused it can record that it did (issue #5845).
  Future<({String id, bool logged})> _findOrLogSighting(
    String diveId,
    String speciesId, {
    String? newId,
  }) async {
    final existing = await _existingSightingId(diveId, speciesId);
    if (existing != null) return (id: existing, logged: false);
    final created = await _species.addSighting(
      diveId: diveId,
      speciesId: speciesId,
      id: newId,
    );
    return (id: created.id, logged: true);
  }
}
