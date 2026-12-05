# Species to review: photo strips, Yes / No, and a preview that keeps decisions

Release: v1.8.8. Builds on the review page from #4727 (PR #4734) and its
phone layout fix (#5127).

## Why

Species to review is hard to work through:

- You cannot see what you are deciding. Each species shows one 56 px crop;
  the rest of its photos hide behind a row tap that nothing on screen
  advertises.
- Looking closer costs your work. Tapping a crop opens the media viewer, and
  with any decision made the page first asks to discard every decision.
- The words do not explain themselves. Confirm / Remove (the app's tags) and
  Add / Dismiss (its suggestions) settle as Confirmed, Removed, Added or
  Dismissed, and a row whose photos got different answers says Decided. To
  the diver all of these mean one of two things: this species is on the
  photo, or it is not.
- Two tap targets in one row do different things (the crop opens the viewer,
  the text expands the row).

Success: a diver back from a trip can work down the page, see every photo
each species was found on, look at any of them large without losing what
they decided, and never wonder what a label means.

## Goals

- Every photo of a species is visible on the page as a crop, with no
  expanding.
- A preview on top of the page shows one photo large with the animal boxed,
  steps through the species' photos, and decides each one, all without
  touching the held decisions except through its own buttons.
- One vocabulary: **Yes / No** to decide, **Tagged / Not tagged** as the
  result, **Tagged on 3 of 5** for a species whose photos got different
  answers.
- Works from 1 species on 1 photo to dozens of species each on dozens of
  photos, on a phone and on desktop.

## Non-goals

- The save model does not change **(decided)**: decisions are held until
  Save, written as one History entry, Cancel or leaving with decisions asks
  first. Only the prompt before opening a photo goes.
- What a decision writes does not change: Yes on an app tag still confirms
  it, No still removes it with what it created; Yes on a suggestion still
  tags the species, No still dismisses it.
- No change to how the review is gathered (`SpeciesReviewRepository`,
  `species_review_rules.dart`) beyond carrying each item's box.
- The media viewer itself does not change.

## Anti-goals

- A preview that writes anything on its own. Every decision stays held
  until the page's Save.
- A row that grows with its photo count. A species on 40 photos is one row
  the same height as a species on 1.

## Decisions

| Topic | Decision |
| --- | --- |
| Save model | Held until Save, one History entry, as #4727 **(decided)** |
| Photos of a species | One-line strip of crops; the last tile reads **+N** when more do not fit and opens the preview at the first hidden photo **(decided)** |
| Words | Buttons **Yes** / **No** for tags and suggestions alike; results **Tagged** / **Not tagged**; a split row reads **Tagged on {n} of {total}** **(decided)** |
| Sections | Two kept, plainer headings: **The app tagged these** (with **Yes to all**) and **The app thinks these might be** **(decided)** |
| Tapping a crop | Opens the preview at that photo **(decided)** |
| Preview build | Its own route over the page (full screen on a phone, a large dialog on desktop), reading and changing the page's held decisions through a shared notifier **(decided)** |
| Opening the media viewer | From the preview's **Open in viewer**; no discard prompt; held decisions stay and `prunedTo` drops any the viewer makes stale **(decided)** |
| Go to dive in that viewer | Hidden (`showGoToDive: false`), so nothing can close the review page past its Save / Discard check **(decided)** |
| After Yes or No in the preview | Stays on the photo, showing its result and Undo; the diver steps on **(decided)** |
| The "(2 tagged, 3 suggested)" line | Dropped; the preview says per photo whether the app tagged or suggested it **(decided)** |
| Translations | Written for every locale in this PR, for new keys and for keys whose English changes **(builder's call)** |

## Approaches considered (how the preview is built)

1. **Its own route, shared decisions (picked).** The page owns a
   `ValueNotifier<SpeciesReviewEdits>`; the preview listens to it and calls
   back into it. Back returns to the page with everything kept. Route
   handling, focus and the system back gesture come for free.
2. **A panel drawn inside the page.** No hand-off of state, but back, focus,
   phone layout and the page's own `PopScope` all have to be hand-built
   around a Stack layer. Rejected for that cost.
3. **The existing media viewer, read-only, decisions kept.** Least new code,
   but the diver still cannot decide while looking, which is the point of
   the request. Kept only as the preview's **Open in viewer**.

## The page

```
Species to review                         Cancel     Save
Dive 42, Punta Sur

 The app tagged these                           Yes to all
 Lionfish                                        Yes    No
 on 5 photos · Recorded nearby
 [crop✓] [crop] [crop✕] [crop] [+1]

 Moray eel                       Tagged on 2 of 3     Undo
 on 3 photos
 [crop✓] [crop✓] [crop✕]

 The app thinks these might be
 Hawksbill turtle                                Yes    No
 on 1 photo
 [crop]
```

- A row: the species' name, the count line and Recorded nearby (as today),
  the row's Yes / No (or its result and Undo once every photo is decided),
  then the strip. On a narrow width (below `kReviewRowNarrow`) the buttons go
  under the text as today.
- The strip: crops of one size (56 px; the builder may tune it within the
  spacing scale), best first then the row's order, with as many as fit the
  row's width. When more remain, the last visible slot becomes a **+N** tile
  for the count not shown. Each crop is a button labelled with the species
  and its position ("Lionfish, photo 2 of 5"); a decided crop carries a small
  badge, a check for Tagged and a cross for Not tagged, coloured from the
  theme's success and error roles.
- Tapping a crop or the +N tile opens the preview at that photo. The row
  text no longer toggles anything; `_expanded` and the per-item lines go.
- Row Yes / No decide every photo of the species not yet decided, as
  `decideRow` does today. The row's result reads Tagged, Not tagged or
  Tagged on {n} of {total} once every photo has a decision.
- **Yes to all** (per dive) and **Yes to all dives** (the log-wide line)
  replace Confirm all and Confirm all dives, same behaviour.
- A video's crop shows as today, with the existing video marker if
  `MediaItemView` draws one.

## The preview

```
 ‹  Lionfish                                   Open in viewer
    Dive 42, Punta Sur · The app tagged this

          ┌──────────────────────────────┐
          │                              │
          │        ┌──────┐              │
          │        │ fish │              │
          │        └──────┘              │
          └──────────────────────────────┘

     ‹   2 of 5   ›                    Yes        No
                                   (or: Tagged · Undo)
```

- Opens on the tapped photo; steps through that species' photos only, with
  previous and next buttons, swipe on touch, and the arrow keys on desktop.
- A photo shows whole with the animal's box drawn over it, when this item
  has an identification box and the photo is on this device. Otherwise
  (videos, a tag with no identification, a photo not on the device) it shows
  the crop large, else the thumbnail, the same fallback the strip uses.
- The second line says where the photo is from and whether the app tagged
  or suggested it ("The app tagged this" / "The app suggests this").
- **Yes** / **No** decide this photo only (`decideItem`); a decided photo
  shows its result and **Undo** (`undoItem`). Deciding does not move to the
  next photo **(decided)**: the diver keeps control of what they look at.
- **Open in viewer** pushes the existing `MediaViewerPage` for the species'
  photos at the current one, with no discard prompt and with Go to dive
  hidden (`showGoToDive: false`).
- Back (button, gesture, Escape) returns to the page; nothing is lost.
- If a reload removes the species' row while the preview is open (for
  example a change made in the viewer), the preview closes. If it removes
  only the photo on screen, the preview moves to the next photo, else the
  previous one **(builder's call)**.

## Data

The box is read only for the photo on screen, by `reviewBoxProvider`
(media id and the item's `cropIdentificationId`), from the identifications
this device holds for that photo. `ReviewItem` does not change. No
schema change, no sync change.

## Words

New or changed strings, in every ARB file:

| Key | English |
| --- | --- |
| `speciesReview_tagged` | The app tagged these |
| `speciesReview_suggested` | The app thinks these might be |
| `speciesReview_yes` | Yes |
| `speciesReview_no` | No |
| `speciesReview_resultTagged` | Tagged |
| `speciesReview_resultNotTagged` | Not tagged |
| `speciesReview_resultSplit` | Tagged on {tagged} of {total} |
| `speciesReview_yesToAll` | Yes to all |
| `speciesReview_yesToAllDives` | Yes to all dives |
| `speciesReview_more` | +{count} |
| `speciesReview_photoOf` | {name}, photo {index} of {total} |
| `speciesReview_previewTagged` | The app tagged this |
| `speciesReview_previewSuggested` | The app suggests this |
| `speciesReview_openInViewer` | Open in viewer |
| `speciesReview_notSpecies` | Not {name} (the tooltip on No) |
| `speciesReview_moreLabel` | 1 more photo / {count} more photos (the +N tile read out) |
| `speciesReview_position` | {index} of {total} |
| `speciesReview_previous` | Previous photo |
| `speciesReview_next` | Next photo |

Keys the page no longer uses (Confirm, Remove, Add, Dismiss, Confirmed,
Removed, Added, Dismissed, Decided, item Tagged by the app / Suggested,
Confirm all, Confirm all dives, the mixed "(n tagged, m suggested)" line) are removed if nothing else reads them.
`settings_speciesId_autoApplyDescription` ("You confirm each one in Species
to review") still reads correctly and stays.

## Testing

- Widget tests for the row: strip fits N crops at phone and desktop widths
  and shows +N; badges follow decisions; Yes / No / Undo; the split label.
- Widget tests for the preview: opens on the tapped photo, steps, Yes / No /
  Undo change the page's held decisions, back keeps them, box drawn when
  present and the crop fallback when not.
- Page test: opening a crop with decisions held shows no discard dialog and
  Save still writes them; Open in viewer shows no discard dialog.
- Existing page tests updated for the new keys and words.

## Left to the builder

- Exact crop size, spacing and badge styling, from the spacing and colour
  APIs in `docs/developer/ui-conventions.md`.
- Whether the preview's dialog-or-fullscreen breakpoint reuses an existing
  helper.
- Splitting the preview into its own file (it will be) and keeping each file
  under the 400-line guide.
