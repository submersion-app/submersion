import 'package:flutter/foundation.dart';

import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/services/sighting_species_changer.dart';
import 'package:submersion/features/media/data/services/species_tag_removal.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';

/// The dive's sightings, edited on the Sightings card.
///
/// Written at Save, after the dive, as the old dive form's save wrote them: a
/// loaded sighting missing now is deleted, a loaded one changed is updated, and
/// one the sitting added (an id that was not loaded) is added under an id of
/// the database's own. A loaded one given another species is changed through
/// [SightingSpeciesChanger], which merges it into the dive's sighting of that
/// species if there is one. A loaded sighting the editor has already merged
/// into another (listed in its [Sighting.mergedSightingIds]) is merged in the
/// store the same way, in one plan with the species changes; when one of the
/// rows it folded in has left the dive meanwhile, the survivor is left as
/// stored instead, since its copy carries that row's details. A sighting stored
/// meanwhile that the sitting never loaded is not touched. The order carries
/// no meaning.
final diveSightingsList = SittingList<Dive, Sighting>(
  key: 'sightings',
  cardId: DiveDetailSectionId.sightings.name,
  read: (dive) => SpeciesRepository().getSightingsForDive(dive.id),
  // Every species the app created that a step frees waits for the whole
  // write: a later step may give it to another row (issue #5884).
  write: (dive, loaded, held) => SpeciesTagRemoval.deferringSpeciesRemovals(
    () async {
      final repository = SpeciesRepository();
      final loadedById = {for (final s in loaded) s.id: s};
      // Only rows still on this dive: one a sync moved to another dive since
      // the sitting read it is that dive's now (issue #4527).
      final onDive = {
        for (final s in await repository.getSightingsForDive(dive.id)) s.id,
      };
      final current = adoptStoredAbsorbed(
        held,
        loadedById.keys.toSet(),
        onDive,
      );
      final currentIds = {for (final s in current) s.id};
      // Stored rows the editor already merged into another stored row
      // (issue #5884): merged in the store, with their photo tags, rather
      // than deleted. One whose survivor is gone too is deleted with it.
      // A survivor whose folded row a sync moved off this dive (or deleted)
      // meanwhile carries that row's amount, notes and time in its copy, which
      // would be written as stale; it is left as stored. Its other absorbed
      // rows still on the dive are merged into it from the store instead (see
      // `folds` below), so the diver's change of their species holds.
      final stale = <String>{
        for (final survivor in current)
          if (loadedById.containsKey(survivor.id) &&
              onDive.contains(survivor.id) &&
              survivor.mergedSightingIds.any(
                (id) => loadedById.containsKey(id) && !onDive.contains(id),
              ))
            survivor.id,
      };
      final merges = <String, Sighting>{
        for (final survivor in current)
          if (loadedById.containsKey(survivor.id) &&
              onDive.contains(survivor.id) &&
              !stale.contains(survivor.id))
            for (final id in survivor.mergedSightingIds)
              if (loadedById.containsKey(id) &&
                  onDive.contains(id) &&
                  !currentIds.contains(id))
                id: survivor,
      };
      // Rows folded into a survivor a sync moved to another dive meanwhile:
      // the merge is skipped and they stay as stored, with their photo tags.
      final orphaned = <String>{
        for (final survivor in current)
          if (loadedById.containsKey(survivor.id) &&
              (!onDive.contains(survivor.id) || stale.contains(survivor.id)))
            ...survivor.mergedSightingIds,
      };
      for (final sighting in loaded) {
        if (!currentIds.contains(sighting.id) &&
            onDive.contains(sighting.id) &&
            !merges.containsKey(sighting.id) &&
            !orphaned.contains(sighting.id)) {
          await repository.deleteSighting(sighting.id);
        }
      }
      for (final sighting in current) {
        final before = loadedById[sighting.id];
        if (before != null &&
            (!onDive.contains(sighting.id) || stale.contains(sighting.id))) {
          continue;
        }
        if (before == null) {
          await repository.addSighting(
            diveId: dive.id,
            speciesId: sighting.speciesId,
            abundance: sighting.abundance,
            count: sighting.count,
            notes: sighting.notes,
            seenAtSeconds: sighting.seenAtSeconds,
          );
        } else if (before != sighting) {
          await repository.updateSighting(sighting);
        }
      }
      // Species changed on stored sightings, and the merges the editor made,
      // are written last (issue #5884), once every other sighting holds its
      // edits, and as one plan: merges are decided against the species each
      // row ends with, so a chain or a swap of species merges nothing, and a
      // survivor whose species changed takes its absorbed rows straight to
      // the new one. The change also moves the photo tags linked to the
      // sightings.
      final changes = {
        for (final sighting in current)
          if (loadedById[sighting.id] case final before?
              when onDive.contains(sighting.id) &&
                  !stale.contains(sighting.id) &&
                  before.speciesId != sighting.speciesId)
            sighting.id: sighting.speciesId,
      };
      // A stale survivor's absorbed rows still on the dive are merged into
      // it with the store's own values, taking the species it has now (a
      // sync may have changed it since the sitting read it).
      final folds = {
        for (final survivor in current)
          if (stale.contains(survivor.id))
            for (final id in survivor.mergedSightingIds)
              if (onDive.contains(id) && !currentIds.contains(id))
                id: survivor.id,
      };
      final changer = SightingSpeciesChanger(species: repository);
      if (merges.isNotEmpty || folds.isNotEmpty) {
        await changer.mergeInto(merges, finalSpecies: changes, folds: folds);
      } else if (changes.isNotEmpty) {
        await changer.changeAll(changes);
      }
      // Whether it changed anything is not asked of a dive's rows.
      return null;
    },
  ),
  same: (a, b) => setEquals(a.toSet(), b.toSet()),
);

/// [held] with each row the sitting added that absorbed stored rows written
/// over the first of them still on the dive (issue #5884): the editor could
/// take a stored row for an unsaved one and fold it into a new row, and a
/// stored row deleted there would leave its photo tags without a sighting.
/// The stored row keeps its id and photo tags and takes the new row's
/// species and values; the other rows it absorbed stay listed, so Save
/// merges them into it.
@visibleForTesting
List<Sighting> adoptStoredAbsorbed(
  List<Sighting> held,
  Set<String> loadedIds,
  Set<String> onDive,
) {
  final heldIds = {for (final s in held) s.id};
  final taken = <String>{};
  final result = <Sighting>[];
  for (final s in held) {
    String? storedId;
    if (!loadedIds.contains(s.id)) {
      for (final id in s.mergedSightingIds) {
        if (loadedIds.contains(id) &&
            onDive.contains(id) &&
            !heldIds.contains(id) &&
            !taken.contains(id)) {
          storedId = id;
          break;
        }
      }
    }
    if (storedId == null) {
      result.add(s);
      continue;
    }
    taken.add(storedId);
    result.add(
      s.copyWith(
        id: storedId,
        mergedSightingIds: {...s.mergedSightingIds}..remove(storedId),
      ),
    );
  }
  return result;
}
