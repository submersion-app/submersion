# Tabbed section headers on phone: landscape room and course card text

Issue: #5947

## Problem

On a phone, Training (Certifications | Courses) and Media (Photos/Videos |
Documents) stack their header in rows that leave the content almost no room in
landscape (about 15 % of the height for the course list, no full photo in the
Library), the Media sub-tabs are clipped to a few letters in portrait, and the
course card's status chip leaves its title and date only a few characters.

## Design

### 1. Phone app bar of a tabbed list (Certifications, Courses, Documents)

`sectionHeaderPhoneAppBar` in `lib/shared/widgets/section_header_title.dart`
builds the phone app bar for every list that shows a `SectionHeaderTitle`, so
the three lists stop building it each on their own.

- The actions sit **beside** the section switch whenever the switch's natural
  width (measured with the toolbar style, `SectionHeaderTitle.appBarTitleWidth`)
  plus one touch target per action fits the bar. Only when they do not fit do
  they move to the row under the switch, as before. A portrait phone keeps two
  rows for Training (4 or 5 actions); Documents (one action) and every
  landscape phone get one row.
- At **compact height** (`isCompactHeight`, window height below 480 dp, i.e. a
  phone in landscape), the entry count under the switch is left out, so the
  bar is one toolbar high.
- At compact height a list can hand the bar an `inline` widget that takes the
  room between the switch and the actions. Courses passes its status filter
  chips, which then leave the body, so the course list gets the whole height
  under one 56 dp bar.

### 2. Media header on phone

- **Portrait:** the sub-tab row ("Library | Equipment") keeps the tabs at their
  natural width and shows as many action buttons as fit after them. The others
  move into a "more" menu at the row's end, with the same icons and names. No
  tab is clipped any more.
- **Landscape (compact height):** the sub-tabs join the switch's row as the
  inline row of `sectionHeaderPhoneAppBar`, with the actions at its end, so the
  header is one toolbar row over the Library's own toolbar.

### 3. Course card on narrow widths

Below 600 dp of card width the status chip is left out. The status word moves
to the front of the subtitle, in the status colour, so the status still has an
icon and a word (ui-conventions "Status is never colour alone"). The subtitle
on narrow cards is status, date, agency; the instructor stays in the
semantics label. Upcoming courses get their own icon (`event_outlined`), so the
icon tells all three states apart. Title and subtitle get the width the chip
took. Row height is unchanged (#3382).

## Decisions

| Question | Chosen | Rejected | Why |
| --- | --- | --- | --- |
| Make the header scroll away with the list? | No | Floating `SliverAppBar` / `NestedScrollView` | The lists own their scroll controllers (keyboard navigation, scrubber, drag-select grid); a nested scroll view would touch every one. One-row headers already give the list about three times the room. |
| When are actions beside the switch? | When they fit, by measured width | Only in landscape | A width rule also gives Documents one row in portrait and never clips the switch. |
| What is "compact height"? | Window height below 480 dp | Orientation | Orientation says nothing about the room; a tablet in landscape has plenty. 480 dp clears every phone in landscape and no tablet. |
| Drop the course status chip outright? | Move the word into the subtitle | Icon only | The standing rule wants an icon and a word for every status. |
| Media actions that do not fit in portrait | "More" menu | Second row / smaller icons | A row costs height; smaller icons break the 48 dp touch target. |
| Landscape Media layout | Sub-tabs inline in the app bar row | The master-detail two-row pane layout | The pane layout uses the smaller pane title style, so the switch would change size when moving to Documents, which keeps the app bar; it would also need its own status bar inset and tab-slide pin. Inline tabs give the same row count with the existing app bar. |
| Bottom padding under the course list | Unchanged (80 px) | Derived from the FAB | The extended FAB is a fixed 56 dp plus a 16 dp margin, so 80 px already lets the last card clear it; the screenshot showed the list mid-scroll. |
| Empty course list at compact height | Scrolls | Fixed column | Under a two-row header (large text) the empty state overflowed a landscape phone. |
| Bottom navigation in landscape | Out of scope | Rail on landscape phones | App-wide change, noted in the issue. |
