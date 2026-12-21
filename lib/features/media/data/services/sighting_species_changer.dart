import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/species_tag_removal.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';

/// What changing a sighting's species would touch (issue #5884), for the
/// confirmation shown before it is made.
class SightingSpeciesChangePreview {
  const SightingSpeciesChangePreview({
    required this.sighting,
    required this.photoTags,
    this.mergesInto,
  });

  /// The sighting as stored.
  final Sighting sighting;

  /// The sighting of the new species the dive already has, which this one
  /// would be merged into; null when the dive has none.
  final Sighting? mergesInto;

  /// How many photo and video tags are linked to the sighting and change
  /// species with it.
  final int photoTags;

  bool get isMerge => mergesInto != null;
}

/// Changes the species sightings record, with the photo tags linked to them.
///
/// A sighting row keeps its id, amount, time and notes; only its species
/// changes, so sync sees one edit. When the dive already has a sighting of
/// the new species the two become one, as [mergeSightings] defines.
class SightingSpeciesChanger {
  SightingSpeciesChanger({
    SpeciesRepository? species,
    MediaSpeciesRepository? tags,
    MediaIdentificationRepository? identifications,
  }) : _species = species ?? SpeciesRepository(),
       _tags = tags ?? MediaSpeciesRepository(),
       _identifications = identifications ?? MediaIdentificationRepository() {
    _removal = SpeciesTagRemoval(tags: _tags, species: _species);
  }

  final SpeciesRepository _species;
  final MediaSpeciesRepository _tags;
  final MediaIdentificationRepository _identifications;
  late final SpeciesTagRemoval _removal;

  /// What changing [sightingId] to [speciesId] would do, or null when the
  /// sighting is not stored or already is of that species.
  Future<SightingSpeciesChangePreview?> preview(
    String sightingId,
    String speciesId,
  ) async {
    final sighting = await _species.getSightingById(sightingId);
    if (sighting == null || sighting.speciesId == speciesId) return null;
    return SightingSpeciesChangePreview(
      sighting: sighting,
      mergesInto: await _existing(sighting, speciesId),
      photoTags: (await _tags.tagsForSighting(sightingId)).length,
    );
  }

  /// Whether [sightingId] is stored.
  Future<bool> isStored(String sightingId) async =>
      await _species.getSightingById(sightingId) != null;

  /// How many photo and video tags are linked to [sightingIds] together.
  Future<int> photoTagCount(Iterable<String> sightingIds) async {
    var count = 0;
    for (final id in sightingIds) {
      count += (await _tags.tagsForSighting(id)).length;
    }
    return count;
  }

  /// Changes [sightingId] to [speciesId]. Returns the id of the sighting
  /// that holds the animals afterwards: [sightingId], or the dive's own
  /// sighting of the species when they were merged. Null when there is no
  /// such sighting.
  ///
  /// [renameAccepted] off leaves the animals accepted on the photos as they
  /// are, for a caller that renames them itself, all at once: the photo
  /// viewer's Save, where a chain of changes renamed one by one would move
  /// an animal twice.
  Future<String?> change(
    String sightingId,
    String speciesId, {
    bool renameAccepted = true,
  }) async => (await _tags.inTransaction(
    () => _changeAll({sightingId: speciesId}, renameAccepted: renameAccepted),
  ))[sightingId];

  /// Gives every sighting in [finalSpecies] (id to the species it ends
  /// with) its species, as one plan. Merges are decided against the species
  /// every row ends with, never against what is stored half way: a chain
  /// (A to B while B to C) merges nothing, and a swap swaps.
  ///
  /// The rows get their species first, two rows of one species on a dive
  /// being allowed for the moment; then each row that moved becomes one with
  /// the dive's rows of its new species, and each tag that moved with the
  /// photo's tag of its new species. Two rows or tags of one species that
  /// the change did not move stay apart. A row
  /// that already had the species survives a merge; among rows that all
  /// changed, the first. Returns, per sighting, the id that holds its
  /// animals afterwards; a sighting that is not stored is absent. All of it
  /// is one transaction.
  Future<Map<String, String>> changeAll(Map<String, String> finalSpecies) =>
      _tags.inTransaction(() => _changeAll(finalSpecies));

  /// Merges stored sightings into stored sightings of their dive, as an
  /// edit has already combined them (issue #5884), and gives the rows in
  /// [finalSpecies] (id to the species it ends with) their species, all as
  /// one plan. Each key of [into] is absorbed by the sighting it maps to,
  /// which is then written with the amount, notes and time it holds; each
  /// key of [folds] is absorbed by the sighting it names, which keeps its
  /// stored values with the absorbed row's combined by [mergeSightings] (a
  /// survivor whose own copy is stale).
  ///
  /// An absorbed row takes the species its survivor ends with, so every
  /// merge is decided against the species the rows end with, never against
  /// one a survivor is leaving. The store ends as a species change merging
  /// the rows would leave it: the absorbed row is deleted, its photo tags
  /// move to the survivor and no longer count as having created a sighting,
  /// and a photo's two tags of one species become one. A row already of the
  /// survivor's species (two rows of it the diver logged apart) is merged
  /// the same way, its tags keeping their species. A pair whose rows are not
  /// both stored on one dive is skipped. All of it is one transaction.
  Future<void> mergeInto(
    Map<String, Sighting> into, {
    Map<String, String> finalSpecies = const {},
    Map<String, String> folds = const {},
  }) => _tags.inTransaction(() async {
    final plan = {...finalSpecies};
    final merging = <String>{};
    final keep = <String>{};
    final survivors = <String, Sighting>{};
    final pairs = {
      for (final MapEntry(:key, :value) in folds.entries) key: value,
      for (final MapEntry(:key, :value) in into.entries) key: value.id,
    };
    for (final MapEntry(key: absorbedId, value: keptId) in pairs.entries) {
      final absorbed = await _species.getSightingById(absorbedId);
      final kept = await _species.getSightingById(keptId);
      if (absorbed == null ||
          kept == null ||
          absorbed.id == kept.id ||
          absorbed.diveId != kept.diveId) {
        continue;
      }
      plan[absorbedId] = finalSpecies[kept.id] ?? kept.speciesId;
      merging.add(absorbedId);
      keep.add(kept.id);
      if (into[absorbedId] case final survivor?) survivors[kept.id] = survivor;
    }
    if (plan.isEmpty) return;
    await _changeAll(plan, keep: keep, merging: merging);
    for (final survivor in survivors.values) {
      await _species.updateSighting(survivor);
    }
  });

  /// [merging] names rows of [finalSpecies] merged into their dive's row of
  /// the species they end with even when their own species does not move
  /// (see [mergeInto]); [keep] names the rows that survive such merges.
  Future<Map<String, String>> _changeAll(
    Map<String, String> finalSpecies, {
    Set<String> keep = const {},
    Set<String> merging = const {},
    bool renameAccepted = true,
  }) async {
    final rows = <Sighting>[];
    for (final id in finalSpecies.keys) {
      final row = await _species.getSightingById(id);
      if (row != null) rows.add(row);
    }
    final moving = [
      for (final row in rows)
        if (row.speciesId != finalSpecies[row.id]) row,
    ];
    final result = {for (final row in rows) row.id: row.id};
    final movingIds = {for (final row in moving) row.id};
    // The rows that become one with their dive's rows of their species.
    final joining = {
      ...movingIds,
      for (final row in rows)
        if (merging.contains(row.id)) row.id,
    };
    if (joining.isEmpty) return result;

    // The photos' tags change species with their sightings, none of them
    // merged yet.
    final oldTags = <MediaSpeciesTag>[];
    final mediaIds = <String>{};
    // Per photo, the species its tags had and now have, for the animals
    // accepted on it.
    final renames = <String, Map<String, String>>{};
    for (final row in moving) {
      final species = finalSpecies[row.id]!;
      await _species.setSightingSpecies(row.id, species);
      for (final tag in await _tags.tagsForSighting(row.id)) {
        oldTags.add(tag);
        mediaIds.add(tag.mediaId);
        renames.putIfAbsent(tag.mediaId, () => {})[tag.speciesId] = species;
        await _tags.changeTagSpecies(
          tagId: tag.id,
          speciesId: species,
          mergeExisting: false,
        );
      }
    }

    // The animals accepted as the old species are the new one's, so the
    // label on the photo names it.
    if (renameAccepted) {
      for (final MapEntry(key: mediaId, value: map) in renames.entries) {
        await _identifications.renameDecided(mediaId, map);
      }
    }

    // One sighting per species and dive, for the rows this change moved or
    // merges: a pair of one species the diver logged apart, which the
    // change did not touch, stays as it is.
    final diveIds = {
      for (final row in rows)
        if (joining.contains(row.id)) row.diveId,
    };
    for (final diveId in diveIds) {
      final groups = <String, List<Sighting>>{};
      for (final s in await _species.getSightingsForDive(diveId)) {
        groups.putIfAbsent(s.speciesId, () => []).add(s);
      }
      for (final group in groups.values) {
        if (group.length < 2 || !group.any((s) => joining.contains(s.id))) {
          continue;
        }
        final survivor = group.firstWhere(
          (s) => keep.contains(s.id),
          orElse: () => group.firstWhere(
            (s) => !joining.contains(s.id),
            orElse: () => group.first,
          ),
        );
        var merged = survivor;
        for (final other in group) {
          if (other.id == survivor.id || !joining.contains(other.id)) {
            continue;
          }
          merged = mergeSightings(merged, other);
          // The tags that move over no longer created a sighting: whether
          // the surviving one was created for a tag is decided by its own.
          for (final tag in await _tags.tagsForSighting(other.id)) {
            mediaIds.add(tag.mediaId);
            if (movingIds.contains(other.id)) {
              await _tags.changeTagSpecies(
                tagId: tag.id,
                speciesId: survivor.speciesId,
                relink: true,
                sightingId: survivor.id,
                createdSighting: false,
                mergeExisting: false,
              );
            } else {
              // A row merged without a species change: its tags keep their
              // species and the marks of what was created for them.
              await _tags.setTagSighting(
                mediaId: tag.mediaId,
                speciesId: tag.speciesId,
                sightingId: survivor.id,
              );
            }
          }
          await _species.deleteSighting(other.id);
          for (final entry in result.entries.toList()) {
            if (entry.value == other.id) result[entry.key] = survivor.id;
          }
        }
        await _species.updateSighting(merged);
      }
    }

    // One tag per species and photo: a tag that changed species merges into
    // the photo's own tag of it, which keeps its row. Tags the change did
    // not move are left as they are.
    final movedTagIds = {for (final tag in oldTags) tag.id};
    for (final mediaId in mediaIds) {
      final groups = <String, List<MediaSpeciesTag>>{};
      for (final tag in await _tags.getTagsForMedia(mediaId)) {
        groups.putIfAbsent(tag.speciesId, () => []).add(tag);
      }
      for (final group in groups.values) {
        if (group.length < 2 || !group.any((t) => movedTagIds.contains(t.id))) {
          continue;
        }
        final keep = group.firstWhere(
          (t) => !movedTagIds.contains(t.id),
          orElse: () => group.first,
        );
        for (final tag in group) {
          if (tag.id == keep.id || !movedTagIds.contains(tag.id)) continue;
          await _tags.changeTagSpecies(tagId: tag.id, speciesId: tag.speciesId);
        }
      }
    }

    // A species the app created for a tag that has changed away from it.
    for (final tag in oldTags) {
      await _removal.releaseCreatedSpecies(tag);
    }
    return result;
  }

  Future<Sighting?> _existing(Sighting sighting, String speciesId) async {
    for (final other in await _species.getSightingsForDive(sighting.diveId)) {
      if (other.speciesId == speciesId && other.id != sighting.id) return other;
    }
    return null;
  }
}

/// [keep] with [absorbed] merged into it, both of one species on one dive.
///
/// - Amount: `SightingAbundance.combine`. Two exact counts add up; Seen
///   gives way to the other side; otherwise the larger REEF group wins, an
///   exact count first placed in its group.
/// - Notes: both when both are not blank, joined by a line break.
/// - Time: the earlier of the two seen-at seconds; the one that has a time
///   when only one does.
Sighting mergeSightings(Sighting keep, Sighting absorbed) {
  final amount = SightingAbundance.combine(keep.amount, absorbed.amount);
  final notes = [
    for (final n in [keep.notes, absorbed.notes])
      if (n.trim().isNotEmpty) n,
  ].join('\n');
  final times = [?keep.seenAtSeconds, ?absorbed.seenAtSeconds];
  final earliest = times.isEmpty ? null : times.reduce((a, b) => a < b ? a : b);
  return keep.copyWith(
    abundance: amount.abundance,
    count: amount.count,
    notes: notes,
    seenAtSeconds: earliest,
    clearSeenAt: earliest == null,
  );
}
