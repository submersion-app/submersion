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

- At **compact height** the actions sit **beside** the section switch when
  the switch's natural width (measured with the toolbar style,
  `SectionHeaderTitle.appBarTitleWidth`) plus one touch target per action fits
  the bar, less the back button a list pushed from Home or the dashboard
  shows. Otherwise, and always at normal height, they stay on the row under
  the switch, as before. In portrait only the height decides, so the tabs of
  one host get the same number of rows and the list does not jump across a
  switch. At compact height each host reserves the room its widest tab needs
  (`SectionTabsHost.appBarTrailingWidth`: Certifications' five actions in
  Training, the Media tab's whole tabs and "more" menu in Media), so its tabs
  make the same call there too.
- At **compact height** (`isCompactHeaderHeight`, window height below 480 dp, i.e. a
  phone in landscape), the entry count under the switch is left out, so the
  bar is one toolbar high.
- At compact height a list can hand the bar an `inline` row
  (`SectionHeaderInline`) that takes the room between the switch and the
  actions. The row keeps the window's text scale, which `AppBar` would cap at
  1.34 for its title, and says how wide and tall it must be at that scale;
  where it does not fit, it stays on a row of its own. Courses passes its
  status filter chips (room for the widest chip, the others scrolling), which
  then leave the body, so the course list gets the whole height under one
  56 dp bar. On the bar an unselected chip takes the page's surface as its
  fill, so its label stays readable on a coloured bar (Tropical, Deep). While
  a selection is open the chips stay out of the body, so starting one does
  not push the list down.

### 2. Media header on phone

- **Portrait:** the sub-tab row ("Library | Equipment") keeps the tabs at their
  natural width and shows as many action buttons as fit after them. The others
  move into a "more" menu at the row's end, with the same icons and names. No
  tab is clipped any more; only where not even the menu fits beside the tabs
  (a very narrow phone at a large text size) does the tab strip scroll.
- **Landscape (compact height):** the sub-tabs join the switch's row as the
  inline row of `sectionHeaderPhoneAppBar`, with the actions at its end, so the
  header is one toolbar row over the Library's own toolbar. Both tabs stay
  whole: the buttons that do not fit after them go into the same "more" menu
  as in portrait, and only where not even the menu fits do the tabs keep their
  own row.

### 3. Course card on narrow widths

Below 600 dp of card width, outside the master-detail layout, the status chip
is left out (the 440 dp master pane keeps it, as the desktop always did). The status word moves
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
| When are actions beside the switch? | At compact height, when the host's widest tab fits by measured width | Whenever they fit by width; each tab on its own | A width rule gave portrait Documents (one action) one row while Photos/Videos kept two, so the list jumped by a row on every switch between them; the same between Courses and Certifications at some widths. |
| What is "compact height"? | Window height below 480 dp | Orientation | Orientation says nothing about the room; a tablet in landscape has plenty. 480 dp clears every phone in landscape and no tablet. |
| Drop the course status chip outright? | Move the word into the subtitle | Icon only | The standing rule wants an icon and a word for every status. |
| Media actions that do not fit in portrait | "More" menu | Second row / smaller icons | A row costs height; smaller icons break the 48 dp touch target. |
| Landscape Media layout | Sub-tabs inline in the app bar row | The master-detail two-row pane layout | The pane layout uses the smaller pane title style, so the switch would change size when moving to Documents, which keeps the app bar; it would also need its own status bar inset and tab-slide pin. Inline tabs give the same row count with the existing app bar. |
| Bottom padding under the course list | Unchanged (80 px) | Derived from the FAB | The extended FAB is a fixed 56 dp plus a 16 dp margin, so 80 px already lets the last card clear it; the screenshot showed the list mid-scroll. |
| Empty course list at compact height | Scrolls | Fixed column | Under a two-row header (large text) the empty state overflowed a landscape phone. |
| Bottom navigation in landscape | Out of scope | Rail on landscape phones | App-wide change, noted in the issue. |
