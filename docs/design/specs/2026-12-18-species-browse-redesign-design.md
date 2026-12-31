# Species section redesign: browsing without the scrolling

Date: 2026-12-18
Release: v1.8.9

## Intent

The Species section was rebuilt as a photo-first life list (issue #5027,
spec `2026-11-25-species-section-revamp-design.md`) and restyled as field
guide plates with a desktop split view (issue #5531, spec
`2026-12-08-species-section-redesign-design.md`). Automatic identification
now fills the life list quickly, and the maintainer reports two problems when
simply browsing it:

- **Too much scrolling.** The default view is one sideways shelf per
  category, each showing about two plates, so every fish sits in a single
  horizontal row. Plates are 4:5 portraits up to 200 wide: a phone shows
  about 4 species per screen in shelves or 6 in the plain grid, and the
  440-wide desktop list pane shows about 7. About 200 px of banners, header
  tiles and controls sit above the first species. The species page itself
  runs to about three phone screens.
- **It is unclear what the UI does.** Practice, the map, sort and the
  cards or list switch are icons with no words; the no-photo filter is an
  icon beside a bare number; the Group by menu shows its value without
  saying it is a grouping; "See all" quietly changes the page's mode.

This redesign makes the list dense and its controls say what they are, and
shortens the species page. It changes layout only.

## Goals

- About three times as many species per screen in the grid, on a phone and
  in the desktop list pane, with one scroll direction.
- Every control on the list carries a word.
- The first species starts near the top of the list.
- The species page is about a third shorter on a phone with the same
  content in the same order.
- Everything the section does today still works: search, the query filter,
  sort, grouping by year first seen, trip and site, the grid or list switch,
  the no-photo filter, practice, the species map, the catalog manager, the
  review banner, the model download prompt, the split view, the life list
  summary, covers, crops and editing in place.

## Non-goals

- The layouts of the catalog manager, the species map, practice and review.
  Only how they are reached changes (decided with the maintainer).
- Search and the query filter, their app-bar actions and their chips.
- The list view's rows, and global search, which shares them.
- Any schema, sync or synced-settings change.
- The media gallery's species filter (issue #1969), generic animal groups
  (issue #5692) and changing a sighting's species (issue #5884).
- The species page's editing model: its cards, pencils and sittings.

## Anti-goals

- A second tile style left beside the new one. The compact tile replaces the
  plate everywhere `SpeciesCard` is used.
- A control that is an icon alone, apart from the app bar's search and filter
  actions (shared with every other list) and the grid or list switch, which
  keeps a tooltip and a semantics label.
- A layout that only works for the typical life list. Five species, 2,000
  species, a species with no photo, a long name, text at 200% and a narrow
  phone must all look deliberate.

## Approaches considered

For the list:

1. **Photo grid** (chosen): small square photos with the name under each,
   three across on a phone, a pinned row of category chips in place of the
   shelves. About 12 species per phone screen, one scroll direction, photos
   still lead.
2. **Compact list**: one-line rows with a thumbnail. About 10 per screen,
   but photos become incidental. Kept as the list side of the existing grid
   or list switch, not as the default.
3. **Groups first**: a front page of nine category tiles, each opening its
   own grid. No scrolling at the top level, but one more tap for every
   species, and Fish is still a long page inside. Rejected: it moves the
   scrolling rather than removing it.

For the species page:

1. **Tighten** (chosen): the same blocks in the same order, each smaller,
   with the description and the sightings folded. About two phone screens
   instead of three, nothing hidden behind another tap, and the editing
   model untouched.
2. **Tabs** (About, Sightings, Photos): about one screen per tab, but the
   page's edit-in-place cards and photo tagging assume one scrolling page,
   so it is a rebuild of a page that was not named as the problem. Rejected.
3. **Leave it**: rejected, the page is part of browsing on a wide window.

For how it is built there is one sensible way: restyle `SpeciesCard`,
`SpeciesBrowseControls`, `SpeciesGroupedView` and the species page's blocks
in place. New widgets beside them would leave dead styles behind.

## Design: the list

Decisions marked (maintainer) were picked from mockups; the rest are the
builder's calls and are marked (call).

### Tile

`SpeciesCard` (`lib/features/marine_life/presentation/widgets/species_card.dart`)
becomes a compact tile:

- A square picture with rounded corners, then the localized common name
  under it, not over it. (maintainer)
- The name takes up to two lines and ellipsizes after that; every tile
  reserves two lines so the grid stays uniform. Many names share a first
  word ("Spotted moray", "Spotted drum"), so one line would hide the part
  that tells them apart. (call)
- One badge at most, over the picture's top start corner: "First seen here"
  inside a trip or site group where that applies, otherwise "New". The
  other rarity badges, the scientific name and the dive count leave the tile;
  they stay on list rows and the species page. (maintainer for New only;
  First seen here is a call)
- No picture: the category tile, as today.
- Selected (the species open beside the list): the two-band ring, drawn on
  the picture.
- The tile is one button to a screen reader, labelled with the name, the
  dive count and the badge.

The widest a tile grows before a column is added (`kSpeciesCardMaxWidth`)
drops from 200 to 128. That gives three columns on phones from 320 to 430
wide, four in the default 440 list pane, two at the pane's 280 minimum and
five at its 700 maximum. `speciesCardHeight` becomes the picture's side plus
the two name lines at the current text scale, and `SpeciesPlateText` and the
scrim constants go away with the overlaid text.

### Category chips

A row of chips pinned above the scrolling list, in the list pane on a wide
window and under the search header on a phone: (maintainer)

- "All" and one chip per category that has species, each with its count
  ("Fish 212"). A category with none is not drawn.
- A chip's number is how many species tapping it would show, given
  everything else that is on. So a category's count follows the search, the
  query filter and the without-photo chip, and ignores the category now
  selected; All counts the same way. (call)
- Tapping a chip narrows the list to that category; tapping the selected
  chip, or All, clears it. This replaces the category shelves, "See all" and
  the Category entry of Group by.
- A last chip, "Without photo 37", in place of the icon-and-number chip. It
  combines with a category, and its number follows the search, the query
  filter and the selected category. It is drawn while that number is above
  zero or while it is on, so it can always be turned off; until the pictures
  have loaded it is not drawn, as today. (call: its place in this row and
  its count)
- The row scrolls sideways when the chips do not fit.

`SpeciesCategoryChips` already exists and is shared with the catalog
manager; it gains optional counts and an optional trailing chip, and the
manager keeps its present look.

### Controls row

Under the chips, scrolling away with the list: (maintainer)

- "Sort: most dives" menu, with today's four orders.
- "Group: none" menu, with None, Year first seen, Trip and Site.
- The grid or list switch at the end.

The two menus share the row's width and ellipsize their values, so a narrow
phone, a long translation or large text shortens a label instead of
overflowing. The "42 species · 310 sightings" line goes: the chips carry the
counts. (call)

`SpeciesGroupBy.category` and the shelf layout are removed, along with
`SpeciesBrowseState.seeAll`. The grouping stays a device preference
(`species_page.group_by`); a stored `category`, or any value this build does
not know, reads as none, and none is the default. (call)

### Life list line

On a phone, the three header tiles above the list become one line,
"300 species · 12 new in 2026", with a chevron. Tapping it opens the life
list summary (totals, growth chart, newest additions) as a bottom sheet;
opening a species from it closes the sheet. (maintainer for the line; the
sheet is a call)

In the split view the list pane's "Life list" row shows the same text and
still returns the details pane to the summary.

### App bar

Search and the query filter stay as they are. The Practice and Map icons and
the one-item overflow become one menu whose items each have an icon and a
name: Practice names, Species map, Manage catalog. (maintainer)

### Banners

The review banner and the model download prompt stay where they are. The
review banner becomes a dense single line. (call)

### List view

The rows of the list side of the switch (`SeenSpeciesTile`) stay as they
are. The same row is a sighted species in global search, so changing it
would change a screen outside this section. (call)

### Order from the top of the list

App bar, review banner (when there is something to review), download prompt
(when there is no model), search header (when open), category chips
(pinned), then scrolling: life list line, controls row, the species.

## Design: the species page

The blocks and their order are unchanged; the two-column rule on a wide
window is unchanged. (maintainer picked "tighten"; the sizes are calls)

| Block | Today | After |
| --- | --- | --- |
| Cover | 16:10, up to 420 tall | 16:10, up to 320 tall |
| Class badge | its own line under the cover | as is |
| Crops strip | 96-point tiles | 64-point tiles |
| Facts | a wrap of four boxes and a chip | one row of four equal cells; a value that does not fit scales down |
| Description | whole text | about three lines, with More and Less when it is longer |
| Where seen | 160-tall map, title in the medium style under a 24 gap | 120-tall map, title in the small style |
| Depth and season | 170 tall | 120 tall |
| Timeline | as is | as is |
| Sightings | 10 rows, then Show all | 3 rows, then "Show all 24" |
| Photos | as is | as is |

The cover keeps its ratio: its names, the Change cover chip and, with no
picture, the Find photos button are laid over it, and a flatter cover has
no room for a two-line name on a narrow phone or at large text. Only its
cap drops, which shortens it on a wide window. The class badge stays in
the header card, which owns the class as an editable field; the facts are
calculated and are drawn as such while the page is unlocked, so an editable
value does not belong among them.

Blocks are separated by one spacing step throughout, and every section title
uses the same small primary style. The description's fold applies to the
locked page only; its editor shows the whole text. A species being created
keeps today's short form.

## Sizes that must hold

- Five species: the grid is one or two rows; chips show only the categories
  present; no empty groups.
- 2,000 species: the grid and list stay lazily built; chip counts are one
  pass over the result.
- Text at 200%: the name lines, chips and menus grow; the chip row scrolls;
  the controls row shortens its labels; nothing overflows.
- A 320-wide phone, the 280-wide pane minimum and right-to-left text.
- Light and dark on every preset: the badge and the ring keep their
  contrast against any photo.

## Constraints

- Colours, type, spacing and radii come from the APIs in
  `docs/developer/ui-conventions.md`; no literals.
- New strings are added to every locale's ARB file.
- No file passes 800 lines; the species page layout stays in its part file.
- Existing `ValueKey`s that tests and deep links use are kept where the
  control survives (`species_sort_menu`, `species_group_by_menu`,
  `species_view_toggle`, `species_more_menu`, `manage_catalog`,
  `species_no_photo_chip`, `species_review_banner`).

## Left to the builder

- The exact name line height and badge inset.
- Whether the life list sheet is draggable full height or fixed.
- The menu item icons.
- How the description fold measures "about three lines" for Markdown.

## Testing

Widget tests under `test/features/marine_life/presentation/` are updated or
added for: the tile (two-line name, one badge, no picture, selected, text
scale), the chips (counts with a search, a category and without-photo on, hidden
empty categories, clearing), the controls row (labelled menus, narrow width), the grouped view
(no shelves, column counts at 320, 390, 440 and 700), the page (menu items,
life list line and sheet, split view row), and each tightened block of the
species page (cover cap, facts row, description fold, sightings fold). The grouping preference test covers a stored `category`.
