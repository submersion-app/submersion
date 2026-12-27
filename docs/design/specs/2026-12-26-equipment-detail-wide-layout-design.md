# Equipment details: a layout that uses a wide page

Date: 2026-12-26
Release: v1.8.9
Status: design, awaiting approval

## Why

The gear item page stacks every card at full width. On a wide window each
card's content sits in the left 250 px or so and the rest of the card is
empty, so the page is long, sparse and hard to scan. The Details card makes
it worse: it is one list of up to fourteen plain label and value rows that
mixes what the item is, how much it has been used and what it cost.

The diver asked for a page that is nicer to look at, more usable, and that
makes good use of a large window.

## Goals

- A wide page shows two columns of cards, so more of the item is visible
  without scrolling and no card is mostly empty.
- The usage figures (dives, dive time, trips, owned for) read at a glance at
  the top of the page.
- The Details card reads as a few short named groups, not one long list.
- A narrow page (a phone, or a slim detail pane beside the gear list) keeps
  one column in the diver's saved card order.
- Nothing moves between columns after the page has drawn: not when a card
  finishes loading, hides itself, or opens its editor.

## Non-goals

- The equipment set page, the gear list and the location pages.
- The card editors. An editor opens in place, at the width of the column its
  card is in.
- A per-card choice of column, or any new synced setting.
- New data, new providers or schema changes. Every figure shown is already
  read by the page today.
- A sticky rail, collapsible cards, tabs, or a second scroll area.

## Anti-goals

- A "deal each card to the shorter column" layout. Cards load at different
  times and several draw nothing when they have nothing to say, so such a
  layout would reshuffle the page as data arrives.
- Losing the taps the page has today: Dives and Trips must still open their
  filtered lists.
- Changing what a narrow page shows beyond the header figures and the group
  headings.

## Approaches considered

Wide layout:

1. **Main column plus side rail (chosen).** Each card kind has a fixed
   column. Long cards get the wide column, short status and reference cards
   the rail. Stable under late loading and open editors.
2. Two even columns with cards dealt to balance height. Fills space best on
   paper, but cards jump columns as data arrives and when an editor grows.
3. One centred column with a width cap. Simple, but the window's extra
   width is still unused, which is the complaint.

Header:

1. **Usage figures in the header (chosen).** Shortens Details by four rows
   and puts the most-read numbers first.
2. Header as today, figures left in Details.

Details card:

1. **Named groups side by side (chosen).** About, Specification, Purchase;
   beside each other when the card is wide, stacked when narrow.
2. One list flowed into two columns. Uses the width but keeps the mix of
   kinds and splits at an arbitrary row.
3. Single list as today.

Rail membership:

1. **All compact cards (chosen):** service clocks, location, passport,
   manufacturer, firmware, transmitter, exposure, twin set.
2. Status cards only (service clocks, location, passport). The rail ends
   early on long pages.
3. A per-card switch in Settings. Most flexible, a new synced setting, and
   more than the problem needs.

## The design

### Page layout

The header card stays pinned at the top, full width, as today. Below it:

- **Wide:** a row of two columns that start level. The rail is 36% of the
  content width, held between 320 and 380 px; the main column takes the
  rest; the gap is `Spacing.s16`. Both columns scroll together in the
  page's one scroll view.
- **Narrow:** one column, exactly as today.

The page is wide when its own content width (the scroll view's width less
its padding) is at least 760 px. The check uses the page's width, never the
window's, because the same page is drawn standalone and inside the
master-detail pane.

The threshold was chosen from the pane's arithmetic. Beside the gear list
the page loses 670 px of the window (navigation rail 190, list 440, divider
and padding 40), so:

| Window | Content width | Layout |
| --- | --- | --- |
| 1280 | 610 | one column; Details shows two groups across |
| 1440 | 770 | main 434, rail 320; Details stacked |
| 1728 | 1058 | main 662, rail 380; Details shows two groups across |

At the low end each column is about as wide as a phone, which every card
and editor already supports. A 960 px threshold was considered and
rejected: it would leave a 1440 px window on one column, which is the
complaint.

Column membership is fixed by card kind:

| Rail | Main column |
| --- | --- |
| serviceClocks, location, passport, manufacturer, firmware, transmitter, exposure, twinSet | diveComputer, details, fills, condition, childItems, photos, divePhotos, observations, components, unitConfigurations, linkedFiles, sharingHistory, serviceHistory, notes, documents |

Membership lives beside the section ids as an exhaustive switch (for
example a `column` getter on `EquipmentDetailSectionId`), so adding a card
kind does not compile until it is placed.

Rules:

- The diver's saved order and visibility (`equipmentDetailSections`) apply
  within each column. A hidden card stays hidden; a card brought in from
  the add strip during an edit sitting appears in its own column.
- Each section still brings its own top gap of 24, so both columns start 24
  below the header and self-hiding cards still take no room.
- The rail opens only when at least one rail card that always draws applies
  to the item and is shown. A rail card that can draw nothing (the
  manufacturer card, and any other the builder finds) never opens the rail
  alone: with only such cards, the page stays one column and they keep
  their place in the saved order. This is decided from the item and the
  settings at build time, never from what a card loaded.
- The main column follows the same rule. Its cards that always draw are
  details, photos, in-dive photos, check-ins, components, unit
  configurations and service history; the others can draw nothing (empty
  notes, a card still loading, one with nothing to say). With none of the
  first kind shown, the page stays one column and the rail cards keep their
  place, so a rail never sits beside a blank main column.
- A new unsaved item, whose sections are a short fixed list, follows the
  same rules.
- The rail is on the trailing side: right in left-to-right locales, left
  in Arabic and Hebrew. Reading and focus order on a wide page is the main
  column, then the rail: each column is its own focus traversal group and
  the main one is ordered first, since tab order by position on screen
  would take the rail's first card before the rest of the main column.

### Header figures

The header card gains a row of figure tiles, built from what the Details
card reads today:

| Tile | Shown | Tap |
| --- | --- | --- |
| Dives | always, except on a fill card; "..." while it is being read; hidden once a read has failed, even with an earlier count in hand | opens the dive list filtered to the item, when above zero |
| Dive time | when above zero, except on a fill card | none |
| Trips | always, except on a fill card; "..." while first read, its last number through a reload; hidden once a read has failed | opens the trip list filtered to the item, when above zero |
| Owned for | when the item is owned and has an ownership duration | none |

These are today's rules for each row, unchanged. The four rows leave the
Details card. An item with no tiles (a fill card that is not owned, a new
unsaved item) has no figure row and no gap for one.

A tile is a value over a small label. The value uses a title-sized text
role and the label a small one in `onSurfaceVariant`; a tappable tile shows
its value in `primary` with a chevron, is a button for assistive
technology with today's semantic labels, and has a 48 px hit target. Counts
are formatted for the locale (15,000 dives must fit), and a long value such
as an ownership duration may wrap to two lines.

Placement: when the header card is at least 720 px wide the tiles sit to
the right of the name block, in the same row; narrower, they sit in a
wrapping row under the name block. The service banner stays last in the
card. Beside the name the tiles take at most 60% of the header's width,
which holds four ordinary figures on one line at the narrowest such header
and leaves a long name its room. The figures are calculated, so they fade
with the rest of the calculated content while the page is unlocked for
editing.

### Details card

The rows are sorted into three groups, each keeping today's row order:

- **About:** status, borrowed from, ownership end date, installed in,
  shared with, brand, model, serial number.
- **Specification:** catalogue specification rows, the first-stage blocks
  of a regulator set, colour, figure position, custom fields.
- **Purchase:** purchase date, price, seller and the other purchase record
  rows. Only for gear the diver owns, as today.

A group with no rows is not drawn. Group headings (a small title in
`onSurfaceVariant`) are drawn only when two or more groups have rows, so an
item with only About rows shows no lone heading under the card's title.

Columns follow the card's own inner width:

- **840 px or more:** three columns, one group each.
- **540 px or more:** two columns. About and Purchase in the first,
  Specification in the second.
- **Narrower:** stacked: About, Specification, Purchase.

The column count is the smaller of what the width allows and the number
of groups that have rows, and the columns share the card's width equally:

- one group with rows spans the whole card, as today;
- two groups with rows take one column each wherever two or more columns
  fit, so About and Purchase without Specification sit side by side;
- three groups in two columns are placed as above.

Label alignment: stacked, all the rows share one `DetailRowGroup`, as
today, so labels line up down the whole card. Side by side, each column is
its own `DetailRowGroup`. The groups are created inside the width check,
never above it, because `DetailRowGroup` rows must not be built by a
layout-time builder below their group.

The card's title row, pencil and divider stay. Columns are separated by a
`Spacing.s24` gap and no rule.

### Settings

The Equipment details card order page gains one caption: on a wide page
the compact cards sit in a side column, and the order applies within each
column.

## Constraints

- Colours, type, spacing and radii come from the APIs in
  `docs/developer/ui-conventions.md`; no literals in new or moved code.
- Units and dates keep using the active diver's settings.
- `equipment_detail_page_sections.dart` is at 735 lines against an 800
  guard: the new widgets go in their own files, and the moved rows should
  leave that file smaller.
- New strings (the three group headings and the settings caption) go
  through l10n in every locale the project ships.
- The page must hold at both ends: an unused mask with three cards and a
  rebreather with every card; a phone at 390 px, the detail pane at 610,
  770 and 1058 px, a standalone page at 1280 px and wider; short and long
  values; light and dark.
- A rail card's editor opens at as little as 320 px, the width of the
  smallest phones; check each rail card and its editor at that width. The
  passport cards put their Open passport button under their text below
  300 px of card width, which is the rail at its narrowest.

## Testing

Widget tests, written first, cover:

- narrow width: one column in the saved order, as today;
- wide width: rail cards beside main cards, saved order kept inside each
  column, hidden cards absent;
- the rail does not open for an item whose only rail cards can draw
  nothing;
- header tiles: each tile's show and hide rule, the Dives and Trips taps,
  loading and zero states, no row for a fill card that is not owned;
- Details: group membership and order, headings only with two or more
  groups, one, two and three columns by width, label alignment within a
  column;
- the existing page tests that find the Dives, Trips, Dive time and Owned
  for rows in Details are moved to the header.

## Left to the builder

- The tile widget's exact text roles and padding, and whether an existing
  shared stat widget fits.
- The exact breakpoints may move by a few tens of pixels if a test width
  shows a cramped case; the three thresholds stay named constants.
- Which rail cards, besides the manufacturer card, can draw nothing.
- How the Specification group learns it has rows while a regulator's first
  stages are still loading; a heading that arrives with the rows is fine.
- File and widget names.

## Follow-ups not in this change

None planned.
