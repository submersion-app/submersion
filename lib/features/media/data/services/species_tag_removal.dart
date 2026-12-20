import 'dart:async';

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

  static final _deferredKey = Object();

  /// Runs [body] with every removal of a species the app created held back
  /// until [body] has finished (issue #5884): a plan of several tag writes
  /// (a chain of changes, or a tag removed while another changes to its
  /// species) can free a species that a later step of the plan gives to
  /// another tag, and deleting it part way would fail that step's foreign
  /// key. Each held removal then runs by the usual guards, against the tags
  /// as the plan left them. Inside a deferral already open, [body] joins
  /// it.
  static Future<T> deferringSpeciesRemovals<T>(
    Future<T> Function() body,
  ) async {
    if (Zone.current[_deferredKey] != null) return body();
    final held = <(SpeciesTagRemoval, MediaSpeciesTag)>[];
    final result = await runZoned(body, zoneValues: {_deferredKey: held});
    for (final (removal, tag) in held) {
      await removal._removeCreatedSpecies(tag);
    }
    return result;
  }

  /// Takes the species [tag] created now, or once the deferral open (see
  /// [deferringSpeciesRemovals]) has finished.
  Future<void> _releaseSpecies(MediaSpeciesTag tag) async {
    final held =
        Zone.current[_deferredKey]
            as List<(SpeciesTagRemoval, MediaSpeciesTag)>?;
    if (held != null) {
      held.add((this, tag));
      return;
    }
    await _removeCreatedSpecies(tag);
  }

  /// Removes the tag linking [mediaId] and [speciesId], with what it
  /// created. No tag is a no-op.
  Future<void> removeTag({
    required String mediaId,
    required String speciesId,
  }) async {
    final tag = await _tags.findTag(mediaId, speciesId);
    if (tag == null) return;
    await _tags.removeTag(mediaId: mediaId, speciesId: speciesId);
    // A tag the diver confirmed made its species theirs. While it stood it
    // kept the species; once it goes the app's tags must not take it, so
    // the claim is made now, whichever tag goes last.
    if (!tag.unconfirmed) await _tags.claimSpecies(speciesId);
    final sightingId = tag.sightingId;
    if (tag.createdSighting && sightingId != null) {
      await _removeCreatedSighting(sightingId);
    }
    if (tag.unconfirmed && tag.createdSpecies) {
      await _releaseSpecies(tag);
    }
  }

  /// Takes the species the app created for [tag], a snapshot of the tag as
  /// it was before its species changed (issue #5884), when nothing else
  /// uses it: the same guards as a removal. Another unconfirmed tag of that
  /// species takes the mark over instead. A tag that is not an unconfirmed
  /// tag that created its species is a no-op.
  Future<void> releaseCreatedSpecies(MediaSpeciesTag tag) async {
    if (tag.unconfirmed && tag.createdSpecies) {
      await _releaseSpecies(tag);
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

  /// What removing the tags of [speciesIds] from [mediaId] would delete
  /// besides the tags, by table (`sightings`, `species`), by the same
  /// guards as [removeTag]: for a preview that must name every deletion
  /// before it happens. Writes nothing.
  ///
  /// A change set can remove several tags of one sighting or species, and
  /// it goes only once all of them have. [leavesToo] says which other tags
  /// the set removes as well, and [countsHere] which of their removals
  /// lists what they take together, so a set lists each record once: by
  /// default nothing else leaves and this removal lists it.
  Future<Map<String, int>> reach(
    String mediaId,
    Iterable<String> speciesIds, {
    bool Function(MediaSpeciesTag tag) leavesToo = _nothingElse,
    bool Function(List<MediaSpeciesTag> holders) countsHere = _always,
  }) async {
    final ours = speciesIds.toSet();
    bool leaves(MediaSpeciesTag t) =>
        (t.mediaId == mediaId && ours.contains(t.speciesId)) || leavesToo(t);
    final tags = [
      for (final speciesId in ours) ?await _tags.findTag(mediaId, speciesId),
    ];

    // Whether the sighting goes once every tag the set removes is gone.
    final goes = <String, bool>{};
    Future<bool> sightingGoes(String sightingId) async {
      final known = goes[sightingId];
      if (known != null) return known;
      final holders = await _tags.tagsForSighting(sightingId);
      final sighting = await _species.getSightingById(sightingId);
      return goes[sightingId] =
          sighting != null &&
          holders.every(leaves) &&
          holders.any((t) => t.createdSighting) &&
          mayRemoveCreatedSighting(
            sighting: sighting,
            otherTagsPointingAtIt: 0,
          );
    }

    final listed = <String>{};
    for (final tag in tags) {
      final sightingId = tag.sightingId;
      if (sightingId == null || listed.contains(sightingId)) continue;
      if (await sightingGoes(sightingId) &&
          countsHere(await _tags.tagsForSighting(sightingId))) {
        listed.add(sightingId);
      }
    }

    var species = 0;
    Map<String, int>? sightingCounts;
    for (final tag in tags) {
      if (!tag.unconfirmed) continue;
      final holders = await _tags.tagsOfSpecies(tag.speciesId);
      final marked = [
        for (final t in holders)
          if (t.unconfirmed && t.createdSpecies) t,
      ];
      // Several tags pass the mark on only among the app's own tags.
      if (marked.isEmpty ||
          !holders.every(leaves) ||
          (holders.length > 1 && !holders.every((t) => t.unconfirmed)) ||
          !countsHere(holders)) {
        continue;
      }
      sightingCounts ??= await _species.sightingCountsBySpecies();
      if (await _speciesGoes(
        marked.first,
        holders,
        sightingGoes,
        sightingCounts,
      )) {
        species += 1;
      }
    }
    return {
      if (listed.isNotEmpty) 'sightings': listed.length,
      if (species > 0) 'species': species,
    };
  }

  static bool _nothingElse(MediaSpeciesTag _) => false;

  static bool _always(List<MediaSpeciesTag> _) => true;

  /// Whether the species [marked] created goes once [holders], every tag of
  /// it, are gone: no sighting of it is left, it is on no site, and it is
  /// unedited since the tag.
  Future<bool> _speciesGoes(
    MediaSpeciesTag marked,
    List<MediaSpeciesTag> holders,
    Future<bool> Function(String sightingId) sightingGoes,
    Map<String, int> sightingCounts,
  ) async {
    final species = await _species.getSpeciesById(marked.speciesId);
    if (species == null) return false;
    final going = <String>{
      for (final t in holders)
        if (t.sightingId case final id? when await sightingGoes(id)) id,
    };
    final otherSightings = (sightingCounts[species.id] ?? 0) - going.length;
    final inUse =
        otherSightings > 0 || await _species.isSpeciesOnAnySite(species.id);
    return mayRemoveCreatedSpecies(
      species: species,
      speciesHlc: await _species.hlcOf(species.id),
      tagHlc: marked.hlc,
      inUseElsewhere: inUse,
    );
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
