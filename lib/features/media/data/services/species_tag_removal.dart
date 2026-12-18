import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/services/app_tag_guards.dart';

/// Removes species tags, and what was created for them, by one rule for
/// every path that drops a tag: untagging, rejecting the app's tag, or
/// deleting the photo (issue #5845).
///
/// A tag that created its dive's sighting takes that sighting with it, by
/// hand or by the app, confirmed or not, when nothing else uses it and the
/// diver has not changed it (see app_tag_guards). When other tags still
/// link it, the "created" mark passes to one of them, so the last tag to go
/// takes the sighting. A sighting the diver logged before tagging carries
/// no mark and always stays.
///
/// A species the app created goes only with an unconfirmed app tag (issue
/// #4727): once the diver confirms the tag the species is theirs.
class SpeciesTagRemoval {
  SpeciesTagRemoval({
    required MediaSpeciesRepository tags,
    required SpeciesRepository species,
  }) : _tags = tags,
       _species = species;

  final MediaSpeciesRepository _tags;
  final SpeciesRepository _species;

  /// Removes the tag linking [mediaId] and [speciesId], with what it
  /// created. No tag is a no-op.
  Future<void> removeTag({
    required String mediaId,
    required String speciesId,
  }) async {
    final tag = await _tags.findTag(mediaId, speciesId);
    if (tag == null) return;
    await _tags.removeTag(mediaId: mediaId, speciesId: speciesId);
    final sightingId = tag.sightingId;
    if (tag.createdSighting && sightingId != null) {
      await _removeCreatedSighting(sightingId);
    }
    if (tag.unconfirmed && tag.createdSpecies) {
      await _removeCreatedSpecies(tag);
    }
  }

  /// Removes every tag on [mediaIds] by [removeTag], for photos about to be
  /// deleted: the FK cascade would drop the tags and leave what they
  /// created. The tags are found in one pass, then removed one at a time,
  /// each read afresh, so a mark handed to a tag on a later photo of the
  /// same batch is taken by that tag in turn.
  Future<void> removeTagsOf(List<String> mediaIds) async {
    final tagged = await _tags.getTagsForMediaIds(mediaIds);
    for (final mediaId in mediaIds) {
      for (final tag in tagged[mediaId] ?? const <MediaSpeciesTag>[]) {
        await removeTag(mediaId: mediaId, speciesId: tag.speciesId);
      }
    }
  }

  Future<void> _removeCreatedSighting(String sightingId) async {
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
    // Still as it was logged for a tag, and other tags link it: the mark
    // goes to one of them. A sighting the diver changed is theirs now.
    final unchanged = mayRemoveCreatedSighting(
      sighting: sighting,
      otherTagsPointingAtIt: 0,
    );
    if (unchanged && others.isNotEmpty) {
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
}
