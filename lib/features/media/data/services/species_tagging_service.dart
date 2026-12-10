import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/services/app_tag_guards.dart';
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
/// sighting of that species when none exists yet. Untagging never removes
/// a sighting; the diver may have logged it independently.
class SpeciesTaggingService {
  final MediaSpeciesRepository _tags;
  final MediaRepository _media;
  final SpeciesRepository _species;

  /// Stores a photo shown but not stored yet (an Immich photo), so it can
  /// be tagged; null when there is none by that id.
  final Future<MediaItem?> Function(String mediaId)? _link;

  SpeciesTaggingService({
    required MediaSpeciesRepository tags,
    required MediaRepository media,
    required SpeciesRepository species,
    Future<MediaItem?> Function(String mediaId)? link,
  }) : _tags = tags,
       _media = media,
       _species = species,
       _link = link;

  /// Tags [mediaId] by hand. A tag the app applied there for the species
  /// becomes the diver's (issue #4727), with its sighting, whichever came
  /// first: the diver named the species.
  Future<MediaSpeciesTag> tagPhoto({
    required String mediaId,
    required String speciesId,
  }) async {
    final item =
        await _media.getMediaById(mediaId) ?? await _link?.call(mediaId);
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
    final sightingId = await sightingIdFor(diveId, speciesId);
    return _tags.addTag(
      mediaId: mediaId,
      speciesId: speciesId,
      sightingId: sightingId,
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

  Future<void> untagPhoto({
    required String mediaId,
    required String speciesId,
  }) => _tags.removeTag(mediaId: mediaId, speciesId: speciesId);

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
  /// or created and linked when the tag has none. A hand tag is left alone.
  Future<void> confirmTag({
    required String mediaId,
    required String speciesId,
  }) async {
    final tag = await _tags.findTag(mediaId, speciesId);
    if (tag == null || !tag.unconfirmed) return;
    String? sightingId;
    if (tag.sightingId == null) {
      final item = await _media.getMediaById(mediaId);
      final diveId = item == null ? null : await _sightingDive(item);
      if (diveId != null) sightingId = await sightingIdFor(diveId, speciesId);
    }
    await _tags.confirmTag(
      mediaId: mediaId,
      speciesId: speciesId,
      sightingId: sightingId,
    );
  }

  /// Removes a tag. When it was the app's and still unconfirmed, the
  /// sighting and the species it created go with it, each only when nothing
  /// else uses it and the diver has not changed it (see app_tag_guards).
  /// When other unconfirmed app tags still use them, the "created" mark
  /// passes to one of those instead, so the last of them to be rejected
  /// takes them; a confirmed or hand tag still using them keeps them, as
  /// the diver's. A confirmed tag is removed as a hand tag is: never its
  /// sighting.
  Future<void> rejectTag({
    required String mediaId,
    required String speciesId,
  }) async {
    final tag = await _tags.findTag(mediaId, speciesId);
    if (tag == null) return;
    await _tags.removeTag(mediaId: mediaId, speciesId: speciesId);
    if (!tag.unconfirmed) return;
    final sightingId = tag.sightingId;
    if (tag.createdSighting && sightingId != null) {
      await _removeCreatedSighting(tag, sightingId);
    }
    if (tag.createdSpecies) await _removeCreatedSpecies(tag);
  }

  Future<void> _removeCreatedSighting(
    MediaSpeciesTag tag,
    String sightingId,
  ) async {
    // By its id, not through the photo's dive: the photo may have moved to
    // another dive since, keeping its link to this sighting.
    final sighting = await _species.getSightingById(sightingId);
    if (sighting == null) return;
    final others = await _tags.tagsForSighting(sightingId);
    if (mayRemoveCreatedSighting(
      sighting: sighting,
      otherTagsPointingAtIt: others.length,
    )) {
      await _species.deleteSighting(sightingId);
      return;
    }
    // Still the app's own: unchanged, and only its unconfirmed tags use it.
    final unchanged = mayRemoveCreatedSighting(
      sighting: sighting,
      otherTagsPointingAtIt: 0,
    );
    if (unchanged && others.every((t) => t.unconfirmed)) {
      await _tags.handOverCreatedMarks(others.first.id, sighting: true);
    }
  }

  Future<void> _removeCreatedSpecies(MediaSpeciesTag tag) async {
    final species = await _species.getSpeciesById(tag.speciesId);
    if (species == null) return;
    final onSite = await _species.isSpeciesOnAnySite(species.id);
    final speciesHlc = await _species.hlcOf(species.id);
    final inUse = onSite || await _species.isSpeciesInUse(species.id);
    if (mayRemoveCreatedSpecies(
      species: species,
      speciesHlc: speciesHlc,
      tagHlc: tag.hlc,
      inUseElsewhere: inUse,
    )) {
      await _species.deleteSpecies(species.id);
      return;
    }
    // Still the app's own: unedited, on no site, and tagged only by its
    // unconfirmed tags (a sighting the app made goes with the last of them).
    final others = await _tags.tagsOfSpecies(species.id);
    final stillTheApps =
        !onSite &&
        others.isNotEmpty &&
        others.every((t) => t.unconfirmed) &&
        mayRemoveCreatedSpecies(
          species: species,
          speciesHlc: speciesHlc,
          tagHlc: tag.hlc,
          inUseElsewhere: false,
        );
    if (stillTheApps) {
      await _tags.handOverCreatedMarks(others.first.id, species: true);
    }
  }

  /// Moves [mediaIds] onto [diveId] (`MediaRepository.reassignMediaToDive`)
  /// and takes their species tags along (issue #5122), as one History entry
  /// labelled as a move.
  ///
  /// A confirmed or hand tag gets the new dive's sighting of its species,
  /// found or created: the rule [tagPhoto] follows for a photo already on a
  /// dive. An unconfirmed tag the app applied links only to a sighting the
  /// diver logged on the new dive, else to none, so confirming it later
  /// creates one there. Sightings on the old dive stay: untagging never
  /// removes a sighting, and neither does a move.
  Future<void> moveMediaToDive(List<String> mediaIds, String diveId) async {
    if (mediaIds.isEmpty) return;
    await ChangeLogScope.bulk(
      DatabaseService.instance.databaseOrNull,
      label: ChangeLogLabels.moveMedia,
      body: () async {
        await _media.reassignMediaToDive(mediaIds, diveId);
        for (final mediaId in mediaIds) {
          for (final tag in await _tags.getTagsForMedia(mediaId)) {
            final sightingId = tag.unconfirmed
                ? await _existingSightingId(diveId, tag.speciesId)
                : await sightingIdFor(diveId, tag.speciesId);
            await _tags.setTagSighting(
              mediaId: mediaId,
              speciesId: tag.speciesId,
              sightingId: sightingId,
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
  }) async {
    final existing = await _existingSightingId(diveId, speciesId);
    if (existing != null) return existing;
    final created = await _species.addSighting(
      diveId: diveId,
      speciesId: speciesId,
      id: newId,
    );
    return created.id;
  }
}
