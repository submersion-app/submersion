# Changing the species of a sighting or a photo tag (issue #5884)

## Intent

A species, once recorded, could not be corrected. A diver who logged the
wrong species, or whose photo was tagged with the wrong one, had to delete
the sighting or tag and enter a new one, losing the count, the time, the notes
and the photo links with it. The species of a sighting and of a photo tag can
now be changed in place.

## Behaviour

- **Sighting on a dive.** In the sighting's edit sheet the species name is
  tappable and opens the species picker. Saving changes only the species. At
  Save of the dive the change is written through `SightingSpeciesChanger`.
- **Photo or video tag.** The species sheet lists every tag under **Change
  species**, each with a button that opens the picker. The change is held in
  the photo's sitting (`SpeciesTagEdits.changed`) and written with the viewer's
  Save through `SpeciesTaggingService.changeTagSpecies`.

## Decisions

| Question | Choice | Rejected alternative | Reason |
| --- | --- | --- | --- |
| How is a changed sighting or tag stored? | The same row gets a new `species_id`. | Delete and create a new row. | The id, the links from photo tags and the sync history stay stable; sync sees one edit, not a tombstone and an insert. |
| How does a held tag change reach Save? | The chip carries `changedFrom` (the stored species id); `SpeciesTagEdits.changed` holds the edits. | Compare the stored and the working species lists. | The lists cannot tell "A became B" from "A removed, B added", and the second deletes and re-creates the row. |
| Merge when the dive has the new species: amount | `SightingAbundance.combine`: two exact counts add; Seen gives way; otherwise the larger REEF group wins, an exact count first placed in its group. | Always add the counts, or always keep the target's. | Adding is only meaningful for exact counts. Abundance-only amounts have no sum, so the larger group is the safest statement. The rule already exists for dive merges. |
| Merge: notes | Both when not blank, joined by a line break. | Keep only the target's. | Nothing the diver wrote is lost. |
| Merge: time | The earlier seen-at second; the only one when only one has a time. | The target's time. | The first sighting of the species is the one a dive log records. |
| Merge: which row survives | The dive's existing sighting of the new species. | The edited one. | It may already be linked from tags and edited; the edited one has no other identity than its old species. Photo tags of both are re-pointed at the survivor, the other row is deleted and tombstoned. |
| Confirmation | Asked in the sightings editor, only when the change merges or retags photos; says how many photo tags change. A plain rename asks nothing. | Always ask; never ask. | A rename is easy to undo; a merge and a bulk retag of photos are not. |
| When is a sighting change written? | At the dive's Save: merges the list already made first, then the other sighting edits, then the species changes. | Immediately when the sheet closes. | The Sightings card holds its edits in a sitting until Save; merging must read the edited rows. |
| Tag keeps which state? | Notes, box and confirmed state stay. The "created its species" mark is cleared. | Count a hand-picked species as a confirmation. | The request says the tag keeps its confirmed state. The new species was not made for the tag, so removing the tag must not delete it. |
| Tag change on a dive photo: the sighting | When the tag is the only one on a sighting it created, and the diver has not edited it (`mayRemoveCreatedSighting`), the sighting changes species (merging if needed). Otherwise the tag links the dive's sighting of the new species: found, or created for a confirmed tag; only found for an unconfirmed app tag. | Always move the sighting; always create a new one. | Moving a sighting that other photos or the diver rely on would change their data; leaving a sighting that only the tag explains would strand it. |
| Created-sighting marks after a merge | The re-pointed tags lose the mark. | Keep the marks. | The surviving sighting was not created for them; keeping the mark would let removing a tag delete a sighting the diver logged. |
| When does the list show a merge? | The editor combines the two rows at once (same amount, notes and time rules), so the sitting holds one row right after the confirmation, whether the rows are stored or not. The dive's stored row of the new species survives, as does a twin of an edited row not stored; otherwise the stored edited row survives with the other folded in. | Merge only at Save, keeping both rows in the list until then. | User testing: a list that still showed the old row, now of the same species twice, until Save looked as if the merge had not happened. Rows added in the sitting or in bulk edit never reach the store merge either. |
| How does Save learn of a merge the list made? | The survivor carries the absorbed row (and any row that one had absorbed) in `Sighting.mergedSightingIds`, a field that is never stored. The sitting write hands each stored absorbed row to `SightingSpeciesChanger.mergeInto`, which merges it into its survivor in the store as a species change would (photo tags re-pointed, created-sighting marks cleared, the row deleted and tombstoned, a photo's two tags of the species made one), then writes the survivor's merged amount, notes and time; one transaction. Cancel or undo drops the list and with it the record. | A plain delete of the absorbed row; a merge list held beside the sitting. | A plain delete would drop or orphan the absorbed row's photo tags. The record on the survivor travels with the list, so undo, Cancel and later edits (deleting the survivor, changing its species, merging it again) need no bookkeeping of their own. |
| Photo already has the new species | The two tags become one: the existing tag's row survives, notes joined, confirmed if either was; the other row is deleted and tombstoned. | Refuse the change. | A photo carries one tag per species. |
| Change species from a label on the photo | The filled pill of a tagged animal opens `TaggedIdentificationSheet`, which gets a Change species button (swap icon). It picks with `pickOneSpecies` and holds the change as the species sheet does (`holdSpeciesChanged`). The button shows only when the photo carries the tag of that species. Pills take taps only while the photo is unlocked (`holdIn`), so a locked photo offers nothing. The button also shows while the change is held (the tag then carries the new species and the old one in `changedFrom`), and the pill names the new species at once: the layers read the stored decisions as Save would leave them (`decisionsRenamedAsHeld`). Changing it again keeps the first origin. | A second change path of its own. | One path and one rule: the change is held in the sitting and written with the viewer's Save. |
| Accepted animals when a sighting's species changes in the dive editor | `SightingSpeciesChanger` renames the accepted identifications on every moved tag's photo (`MediaIdentificationRepository.renameDecided`, old species to new) inside its transaction, as the photo viewer's Save does; a merge needs no extra rename, its tags already moved. | Leave the old name on the label until the photo is next edited. | The label pill would keep naming the old species after the sighting changed. |
| Merge whose survivor left the dive | If sync moved the survivor to another dive since the editor loaded, the merge is skipped and the absorbed row is neither merged nor deleted; it stays as stored with its photo tags. | Delete it with the survivor's other absorbed rows. | The row is the diver's data and its tags would be lost. |
| Change species on a suggestion's pill | No new button. `SuggestionCropView` already has Other species, which tags the species picked for that animal (there is no tag row to change). | A swap action that would need a tag first. | A suggestion is not a tag; choosing another species is tagging it. |

## Sync

No new mechanism. Rows reach other devices through the existing pending marks
and tombstones:

- A changed sighting species goes through `SpeciesRepository.setSightingSpecies`:
  the sighting and its dive are marked pending (`markRecordPending`), as every
  sighting edit is.
- A changed tag is the same `media_species` row with a new `species_id`, marked
  pending: `media_species` rows are clock-guarded and upserted by id, so a peer
  applies the newer row.
- A merge deletes a sighting (`deleteSighting`) or a tag row (`logDeletion`),
  so peers drop the same rows by id, and marks the survivors pending.

Tests assert the pending marks and the tombstones
(`sighting_species_changer_test.dart`, `media_species_change_tag_species_test.dart`).

## Several changes in one sitting

Changes are planned together and decided against the species every row ends
with, never against what is stored half way:

- **Sightings** (`SightingSpeciesChanger.changeAll`): every changed row gets
  its species first, two rows of one species on a dive being allowed for the
  moment; then each dive's rows of one species become one (a row that already
  had the species survives), then each photo's tags of one species. A chain
  (A to B while B to C) merges nothing and a swap swaps.
- **Photo tags** (`SpeciesTaggingService.changeTagSpeciesAll`): a change whose
  target another change is leaving waits for it, so a chain keeps every tag.
  A ring of tags (a swap) hands the species round on the same rows
  (`rotateTagSpecies`), so two tags stay two; a tag left without a sighting
  then gets the dive's sighting of its species as a single change does
  (found, or logged for a confirmed tag). Tags the sitting removed are
  untagged first, even when another tag is changed to their species, so that
  change renames in place and the removal clean-up runs. A target the photo
  keeps (not removed, not itself changed) is merged into.
- **Merges the list made:** a stored row the editor merged into another is
  merged in the store before the other edits, into its survivor's stored
  species; a species change of the survivor then takes the absorbed row's
  photo tags along. A survivor deleted later in the sitting is deleted with
  the rows it absorbed, as any sighting with its tags is. Because the merge
  is made in the list at once, a swap needs the second change first: changing
  A to B while B still exists merges them.
- **A folded row that left the dive:** if a sync moved or deleted a row the
  survivor absorbed after the sitting opened, the survivor's copy still
  carries that row's amount, notes and time. Save then leaves that survivor
  entirely as stored (no merge, no update, no species change from the copy),
  and its other absorbed rows stay as stored too; the moved row is the other
  dive's now. Nothing stale is written; the diver's edits to that one
  sighting are dropped, which the next edit can redo.
- **Duplicates in the sheet:** changing a second stored tag to a species
  another tag is already changed to holds both origins as changed to it
  (`SpeciesTagEdits.changed` has two entries with one target). The photo
  shows the species once: its chip names the first origin in `changedFrom`
  and the others in `alsoChangedFrom`, and is unconfirmed only when all were.
  Save renames the first tag in place and merges the rest into it, as for a
  target the photo keeps (`changeTagSpeciesAll` sees two free renames with
  one target), so one row survives with the notes joined and confirmed if
  either was; `renameDecided` maps every old species. Untagging the shown
  species removes all origins; changing it again moves all. A tag the
  sitting added (not stored) changed to a held target just goes away.
- **Created species:** when the tag that made a species for the app is
  changed away from it, the species goes if nothing else uses it, by the same
  guards as a removal; another unconfirmed tag of it takes the mark otherwise.
- **Transactions:** `changeAll`, `mergeInto`, `changeTagSpeciesAll` and the
  photo editor's tag write each run as one transaction, so a failure leaves nothing half
  changed.
- **Confirmation:** whether a change merges is decided from the sightings the
  sitting holds, not the stored ones; only the photo count is read from the
  store, and it includes the photo tags of the rows the sitting has already
  merged into the edited one.

## Limits

- The species the app created for a tag that is changed away from it goes
  only when it is unedited and unused, as for a removal.
- Bulk edit's sighting rows are not stored yet, so a species change there only
  edits the list; two rows of one species are combined in it at once.
- The editor reads the store once before the question; if the store cannot be
  read, the edited row counts as not stored.
- The sitting write as a whole is not one transaction: each merge, species
  change and plain edit is, so a failure between them can leave some of the
  sitting written.
