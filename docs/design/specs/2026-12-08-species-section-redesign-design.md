# Species section redesign: field guide plates and a desktop split view

Date: 2026-12-08
Release: v1.8.8

## Intent

The Species page (`/species`) was rebuilt as a photo-first life list in
issue #5027. Since automatic species identification (#4734) the list fills up
quickly, and the maintainer finds the page dull to look at: every species is a
small card with a 4:3 picture above a block of text, so a full page reads as a
wall of labels.

Finding a species is not the problem; search works. This is a visual restyle,
plus a split view on wide windows so that looking through species does not
mean opening and closing a full page each time.

## Goals

- The photo is the main thing on every species tile, on phones and desktop.
- On a wide window the section behaves like Dives and Sites: a list pane on
  the left, the selected species on the right.
- With nothing selected, the right pane shows the life list at a glance.
- Everything the page does today keeps working: search, the query filter,
  Group by, sort, the grid or list toggle, the no-photo filter, See all,
  practice, the species map, the catalog manager, the review banner and the
  model download prompt.

## Non-goals

- Search, filtering or any change to how a species is found.
- The media gallery's species filter (issue #1969).
- The species page's own content (hero, facts, sections). It moves into a
  pane; it is not redesigned.
- The catalog manager, practice, review and map pages.
- Any schema, sync or stored-settings change.

## Anti-goals

- A second card style left beside the plate. The plate replaces the card.
- Split-view behaviour that only Species has. No change to
  `MasterDetailScaffold` beyond what every section would get.
- A tile that only looks right with a good photo. A species with no picture,
  a long name, a large text scale and a diver with 2,000 species must all
  look deliberate.

## Approaches considered

1. **Field guide plates** (chosen for the tiles): a tall photo with the names
   set over it and no card chrome. Keeps the uniform grid the page already
   lays out, so shelves, sections and text scaling keep working.
2. **Collection mosaic**: an edge-to-edge photo wall where each group leads
   with one large highlight. More striking, but mixed tile sizes break the
   fixed-height grid and are fragile with missing photos and on phones.
   Rejected.
3. **Desktop split view** (chosen for wide windows, combined with 1).

For the wide window before a species is selected:

1. **Always split** (chosen): plates in the left pane, a life list summary in
   the right. Matches Dives and Sites and uses `MasterDetailScaffold` as it
   is.
2. **Full-width plates that split on click**: a more impressive first view,
   but needs a collapsed state the shared scaffold does not have. Rejected.

For how it is built, there is one sensible way: restyle the existing
`SpeciesCard` into the plate and host the page in the shared
`MasterDetailScaffold`. A split view written just for Species would redo the
resizable divider, URL selection and the unsaved-edit prompt; a new tile
widget beside the old card would leave a dead style behind.

## Design

### The plate

`SpeciesCard`
(`lib/features/marine_life/presentation/widgets/species_card.dart`) becomes
the plate. It is used by the grid, the category shelves, grouped sections and
the new summary pane.

```
+----------------------+
| [New]                |
|                      |
|       photo          |
|                      |
|......dark fade.......|
| Queen angelfish      |
| Holacanthus ciliaris |
| 12 dives             |
+----------------------+
```

- Portrait, 4:5, the picture filling the whole tile (`SpeciesPictureView`,
  `BoxFit.cover`). Rounded corners, no card surface or border below it.
- A dark fade over the lower part of the picture carries the text: the
  localized common name (up to two lines), the scientific name in italics
  (one line, omitted when the species has none), and the dive count. In a
  Trip or Site grouping the "First seen here" line shows as it does today.
- The rarity badge stays at the top start.
- A species with no picture shows the category tile (`SpeciesCategoryTile`)
  with the same text over the same fade.
- The tile's height comes from its width alone (4:5). Text never changes the
  tile's size, and the fade grows upward to stay behind the text. When the
  text does not fit (a large text scale, or a narrow pane: two 120 point
  columns at the master pane's minimum width), lines are dropped in this
  order: the scientific name, then the name's second line, then "First seen
  here". The name, the dive count and the rarity badge always stay, and the
  text never runs under the badge. At a large text scale the fade may cover
  most of the picture; that is accepted.
- The grid's column rule keeps its form, with `kSpeciesCardMaxWidth`
  retuned if the portrait tile needs it; `speciesCardHeight` loses its
  text-block term. Shelf cards (`kSpeciesShelfCardWidth`) use the same plate.
- The selected species' plate in the split view's left pane is marked as
  selected (a fill or ring per the standing rule "selection is a fill";
  never colour alone for semantics: the tile is also `selected` to a screen
  reader).

Contrast: the text on the fade must reach 4.5:1 over any photo and over every
category tile colour, in light and dark. The fade colour and the text colour
come from theme APIs per `docs/developer/ui-conventions.md` (no colour
literals; `blackOrWhiteOn` or a scheme role). If no existing role fits, a
small `ThemeExtension` is added with a contrast test, as that document
requires.

### List mode

The list toggle stays. `SeenSpeciesTile` rows get a larger rounded-square
thumbnail in place of the 40 point circle; the row's text is unchanged. The
selected row in the split view carries `selected` on its `ListTile`. Global
search uses the same tile (`global_search_rows.dart`) and gets the larger
thumbnail too.

### Wide windows: split view

At `ResponsiveBreakpoints.isMasterDetail`, `SpeciesPage` builds a
`MasterDetailScaffold` under its existing app bar, search header and banners:

- **Master pane**: today's `SpeciesGroupedView` with the browse controls,
  minus the `LifeListHeader` (it moves to the summary). Grid mode shows
  plates in as many columns as the pane's width allows (two at the default
  440 points); list mode shows rows. Tapping a plate or row calls the
  scaffold's `onItemSelected` instead of pushing a route.
- **Detail pane**: `SpeciesDetailPage(speciesId: id, embedded: true)`.
- **Summary pane** (nothing selected): the life list at a glance, below.
- Selection lives in the address as `/species?selected=<id>`, like Sites.
- The page's per-visit state (category, sort, no-photo filter, See all) stays
  in `SpeciesPage`'s state, above the scaffold, so selecting a species does
  not reset it.
- **Back to the summary:** the page's app bar spans both panes, so its
  title is outside the scaffold's `MasterDetailSummaryScope`. The master
  pane therefore starts with a "Life list" row built on
  `MasterDetailSummaryLink` (#5330), which clears the selection the way
  every other section's title does. The browse controls' existing
  "N species, M sightings" line stays in the master pane, so the totals are
  never fully out of sight.
- **Opening the section:** it opens on the summary, with nothing selected,
  unless the address names a species. The last-opened species is not
  reopened, the grid is not scrolled to a selected plate, and there is no
  arrow-key navigation between plates. See "Left out on purpose" below.
- The scaffold's `editBuilder`, `createBuilder` and FAB stay unset. A new
  species is still created from the catalog manager at `/species/new`.

Below the breakpoint nothing changes but the plate: the header scrolls above
the grid and a tap pushes `/species/<id>`.

`/species/<id>` remains a full page at every width. Links from dives, sites,
Insights, search and Connections keep opening it as they do now.

### The species page in a pane

`SpeciesDetailPage` gains `embedded` (default false), following
`SiteDetailPage`:

- Embedded, it draws no back arrow and no page `Scaffold` of its own for the
  loading, error and not-found states. The lock button and the menu
  (History, Open in Connections, Suggest for catalog, Delete) stay
  reachable in the pane's own header.
- Editing in place works in the pane as on the page. Changing the selection
  with unsaved work asks first; the scaffold already does this through its
  leave check, and the page must take part the way the embedded site page
  does.
- Deleting the shown species clears the selection (an `onDeleted` callback),
  rather than `context.go`.
- It builds with `RecordEditHost.editPane` where the page calls
  `editScaffold`, as the embedded site page does; that is what joins the
  scaffold's leave check.
- The two-column layout in `_layout` measures the space it is given
  (`LayoutBuilder`) instead of the window (`MediaQuery`), so a narrow pane
  gets one column. The threshold is the builder's call.

### Summary pane

A new widget, shown when nothing is selected:

- The three header tiles from `LifeListHeader`: species seen, new this year,
  and the growth chart (given more height than in the page header).
- "Newest additions": the most recently first-seen species as a row or wrap
  of plates, newest first, at most a dozen. Tapping one selects it, by
  going to `/species?selected=<id>` (the summary builder is given no select
  callback).
- A diver with no sightings sees the page's existing empty state in the
  master pane; the summary shows the totals at zero and omits the plates
  row. A diver with one species sees one plate, not a stretched one.

### Whole range of divers

Checked at both ends before the work is called done: 0, 1, 5 and 2,000
species; species with and without pictures; names of 4 and 60 characters;
text scale 1.0 and 2.0; phone width, a window just past the app's master-detail breakpoint (1100 points), and a wide desktop
window with the master pane at its minimum (280) and maximum (700) widths;
light and dark. The grid stays lazily built (`SliverGrid.builder`).

### Left out on purpose

Sites and Dives also reopen the last-opened record, scroll the list to it and
move the selection with the arrow keys. Species does none of these in this
change. Its master pane is a lazily built grid with foldable sections and
sideways-scrolling shelves, so finding a plate's position means working out
rows across groups, unfolding a section and scrolling a shelf; arrow keys
become two-dimensional. Reopening a species without scrolling to it would
leave a diver with 2,000 species looking at a detail pane whose plate is
nowhere in view, so the reopen is left out with the scroll. Opening on the
summary also gives the life list totals and newest additions a regular
showing. Scroll-to-selected and keyboard navigation can follow as their own
issue if wanted.

## Constraints

- `docs/developer/ui-conventions.md`: colours from theme roles, type from
  `textTheme`, spacing and radii from `Spacing` and `Radii`.
- No emojis; no new dependencies.
- Files stay under 800 lines; `species_page.dart` (333 lines) will likely
  shed its split-view wiring or summary into their own files.
- All new strings go through l10n.
- TDD: widget tests for the plate (with picture, without, long name, large
  text scale, selected), the summary pane, the page at phone and desktop
  widths (tap pushes on a phone, selects on desktop), and the embedded
  species page (no back arrow, delete clears the selection, one column when
  narrow).

## Decided by the maintainer

- A visual restyle, not a change to finding.
- Field guide plates on phones and in every grid.
- A split view on wide windows, always split.

## The builder's calls

Marked as proposals the maintainer has seen and not objected to: the plate's
exact proportions and text lines, the no-picture plate, the larger list
thumbnail, the summary pane's contents, keeping `/species/<id>` a full page,
and leaving the phone layout otherwise unchanged. Added after the builder
check, for the maintainer to confirm: the "Life list" row that returns to
the summary, the order lines are dropped in when text does not fit, and
opening on the summary with no reopen, scroll-to-selected or arrow keys. Left open: the plate's fade and selection styling within the theme
rules, the pane-width threshold for two columns, how many newest additions
show, and file layout.
