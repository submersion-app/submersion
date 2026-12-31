# Findable "Fetch Conditions for All Dives"

## Intent

A diver wanted to fetch missing weather for every dive and could not find a
way to. The action exists ("Fetch Conditions for All Dives", added with the
bulk conditions backfill, and its selection-bar sibling from #4329), but its
only entry point is the overflow menu of the dive list's **Table** view. A
diver who stays in the Detailed or Compact view, which is most of them, never
sees it. The fix is to put the action where divers look, and to offer it at
the moment weather is most often missing: right after an import.

## Goals

- The logbook-wide fetch is reachable from the overflow menu of every dive list
  view (Detailed, Compact, Table), on phone and desktop.
- After an import, the summary offers to fetch conditions for the imported
  dives that are missing them.

## Non-goals

- No automatic fetch on import or save. Fetching stays something the diver
  asks for.
- No Settings entry.
- No change to the fetch itself: what counts as missing, the per-place-per-day
  cache, pacing, and the never-overwrite rule are unchanged.
- The silent Apple Health auto-import has no summary screen and gets no prompt.

## Anti-goals

- Overwriting any recorded value. Only empty fields are filled, as today.
- A prompt that shows when there is nothing it can do (no imported dive with a
  location and a gap).

## Approaches

| Approach | Trade-off |
| --- | --- |
| A. Same menu entry in every list view | Smallest fix for the reported problem; no new surface. |
| B. A, plus a Settings row | A second home that divers would also have to know about. |
| C. A, plus an import-summary prompt | Reaches the diver at the moment weather is missing; one new summary row. |

Picked: **C**. A alone fixes discoverability; the import prompt covers the
common case (freshly imported dives) without the diver having to look.

## Design

### 1. List menus

- Add the `fetch_conditions` entry to the overflow menu of the Detailed and
  Compact views (the phone app bar menu and the desktop master pane menu in
  `dive_list_content.dart`), after Match Sites, as in Table view.
- The entry (icon, label, layout) is one shared widget used by all three
  menus, so they cannot drift apart again. Selecting it runs the existing
  `showFetchConditionsFlow` for the current diver, as Table view does.

### 2. Import summary row

- `ImportSummaryStep` shows a row after the data-quality row:
  "9 dives are missing conditions", with a "Fetch conditions" action on its own
  line underneath (the `TileSubtitleAction` pattern the data-quality row uses).
- **Count:** the dives the import saved, in every profile (a download can
  file dives under another diver, reported through the per-profile outcomes),
  plus the planned dives it filled, that the existing candidate query would
  fill: logged (not planned), located (site coordinates or the dive's own GPS
  fix), and with at least one empty weather field. This is
  `BulkConditionsService.watchCandidateCount` over those ids, re-counted once
  writes settle.
- **Visibility:** shown only when the count is above zero and was read
  without error. The count is re-read when dives or sites change, so matching
  sites from the summary's Match Sites button and coming back can raise it.
  Once a run from the row has completed the row is hidden for good: dives the
  archive had nothing for stay counted, and the same run would only repeat.
- **Tap:** runs the existing flow restricted to the imported dives, without the
  confirm dialog, since tapping the row is the confirmation. Progress and the
  result summary are shown as today.

## Constraints

- Strings are new l10n keys translated into every shipped locale.
- Units: none involved (counts only).
- Large imports: the candidate query already binds dive ids in chunks
  (`kSeriesIdChunkSize`), so an import of thousands of dives stays under
  SQLite's variable limit.

## Left to the builder

- Provider shape for the live count (a family keyed by the imported dive ids).
- Exact placement of the shared menu item file.
