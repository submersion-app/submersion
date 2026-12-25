# Species covers from a folder, and through agent access

Issue: #5694. Release: v1.8.9. Builds on #5771 (PR #5774), which lets a diver
make one outside picture the cover of one species.

Status: approved 2026-12-25.

## Why

A diver with no underwater camera has a life list of category icons. The
reporter of #5694 has 61 species and a picture file for each. Since #5774 a
cover can come from outside the app and reaches the diver's other devices, but
only one species at a time. This makes it one pass over a folder, and lets an
agent choose covers from photos already in Submersion.

## Goals

- Set many species covers from a folder of pictures, matched by the scientific
  name in each file name.
- Show every match first. Nothing is written until the diver confirms.
- Never replace a picture a species already has unless the diver ticks it.
- Let an agent choose or clear a species' cover, with the usual preview,
  approval and revert.

## Non-goals

- No illustration flag, credit, licence or source field. An outside picture is
  an ordinary photo (decided in #5771, confirmed for #5694 on 2026-12-25). It
  shows in the Media library, and it stays the cover until the diver changes it.
- No folder import on phones, tablets or in a browser. Phones pick from Photos
  only (#5771), and the covers reach them through cloud copies.
- No agent access to a file path. The sandboxed Mac app cannot open a file the
  diver has not picked in it, and media is added in the app, not by an agent.
- No matching by common name, and no assigning an unmatched file by hand. The
  diver renames the file, or uses Change cover on the species page.
- No database change.

## Approaches

Folder import:

1. **Chosen: review, then set.** A page of its own lists the matches. One new
   screen, and a wrong or doubled file is seen before anything is written.
2. Set at once, then report. Quicker, but a wrong match has to be found and
   undone on that species' page.
3. An option in the Files tab of Add photos. No new screen, but that tab is
   about matching photos to dives by date, so the option would be hard to find.

Agent access: a `species_covers` record. A `cover_media_id` field on the species
record, as sites and dives have, does not fit: species are shared by every
profile and a cover belongs to one.

## Folder import

### Where it is

The Species page's menu gets **Covers from a folder**, below the species
manager. It shows on desktop only, and is left out in view-only mode like the
other entries that change the logbook. It is sealed in demo mode, as media
import is.

### Flow

1. The system folder dialog opens. Cancelling it changes nothing.
2. The folder and its subfolders are scanned for photos off the main isolate, by
   the existing `scanFolderForMediaFiles` (hidden files skipped, at most 5,000
   files). Videos are left out: a cover from outside is a photo.
3. The review page lists what was found:

```
Covers from a folder

Ready to set (2)                                  [x]
[x] [img]  Common octopus     Octopus vulgaris
           Octopus vulgaris.jpg
[x] [img]  Ribbon eel         Rhinomuraena quaesita
           rhinomuraena_quaesita_1.jpg
           2 pictures: [img*] [img]

Already have a picture (1)                        [ ]
[ ] [now] > [img]  Reef manta ray   Mobula alfredi
                   Mobula alfredi.jpg

Matched no species (1)                             v

                                    [ Set 2 covers ]
```

4. **Set N covers** writes them one after another, with progress. The page then
   says how many were set and names any file that failed, with its reason. One
   failure does not stop the rest. Leaving the page stops after the current one;
   covers already set stay. A species whose cover changed after the list was
   made, such as from a sync, keeps that cover and is named the same way.

### Matching

- A file matches a species when its name contains the species' full scientific
  name as whole words, ignoring case. Spaces, underscores, hyphens and dots
  between words count the same, so `adobe_rhinomuraena-quaesita_2.jpg` matches.
- Every species is considered, built-in and custom, seen or not. Groups have no
  scientific name and never match. A new picture is on no dive, so tagging it
  logs no sighting. A file the diver already has on a dive is reused, and its
  tag logs the sighting there, as tagging a dive photo does everywhere.
- When a custom species repeats a built-in one's name, the built-in one wins, as
  `findSpeciesByScientificName` already decides.
- The longest name wins, so a subspecies is preferred to its species. A file
  naming two species counts for the one named first.
- Several files for one species make one row. The first by file name is chosen,
  and the row's thumbnails let the diver choose another.

### What starts ticked

A species with no picture of any kind starts ticked. A species that already has
one (a chosen cover, a crop or a tagged photo) starts unticked and shows the
present picture beside the new one. If the present pictures cannot all be read,
the species that could not be judged start unticked.

### Empty results

- No photos in the folder: the page says so and offers another folder.
- Photos but no match: the page lists the files and explains the naming rule with
  one example.

### How a file becomes a cover

`SpeciesCoverAdopter` gains a file path beside its picker asset. The rest is what
#5774 does: a picture the diver already has is reused, otherwise it is linked
where it lives and kept with no place, tagged, made the cover, and queued for
cloud copies.

The link must go through `LocalFileHandleFactory`, as the Files tab's does. The
adopter's present import stores a bare path, which a sandboxed Mac loses at the
next launch. `LocalFileLinkService` gains an unplaced link for this.

### Scale

The list builds its rows lazily and decodes thumbnails at their drawn size, so
700 species and 5,000 files scroll as well as five. A format the platform cannot
draw (HEIC on Windows and Linux) shows a placeholder and can still be set. On a
narrow window the file name goes under the species name and cuts in the middle,
keeping its end.

## Agent access

A `species_covers` record, readable and writable, one per profile and species:

| Field | Read | Write |
| --- | --- | --- |
| `species_id` | yes | on create only |
| `media_id` | yes | yes; null clears the cover |
| `identification_id` | yes | no; choosing a photo uses the whole photo |

- `media_id` must be a photo tagged with that species that the profile can see.
  To use an untagged photo, the agent tags it with `species_ids` on `media`
  first, in a change set of its own, as other covers require.
- Creating a cover where the profile already has a record for the species is
  refused, and the message names the record to update.
- Deleting is refused with "set media_id to null". The app never deletes these
  rows, so a deletion cannot race a later choice while syncing.
- After an apply commits, a newly chosen photo is queued for cloud copies, as
  the species page does. If it cannot be, the next backfill picks it up.
- Writes go through `SpeciesCoverRepository`, so preview, approval, the change
  log and revert work as for every other record. Reverting a created cover and
  then choosing one again must work, on this device and on a synced one.

## Tests

- Matching, as a pure function: separators, case, whole words, subspecies, two
  species in one name, groups, custom twins, several files per species.
- What starts ticked, including when the present pictures cannot be read.
- Adopting a file: the bookmark is stored, a picture already in Submersion is
  reused, a failure leaves the old cover.
- The review page: nothing written before confirming, choosing among several
  files, partial failure, empty folder, no matches, narrow and wide windows, and
  a long list.
- The menu entry: desktop only, hidden in view-only mode, sealed in demo mode.
- The agent record: read, create, update, clear, each refusal, another profile's
  cover, revert.

## Also in the change

- Strings in all 12 locales.
- `docs/user/marine-life-and-photos.md` and `docs/developer/agent-access.md`.
- The PR closes #5694 and says plainly that the flag and credit were declined.

## Left to the builder

Widget structure, the route's name, exact wording, and how the page's state is
held.
