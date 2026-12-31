# Compact dive list: optional third and fourth stat

Closes #6240.

## Goal

The compact dive list shows two stats per dive. A diver who wants a third or
fourth, such as RMV, can add them without the rows getting taller: the point
of the view is to show as many dives as possible at once.

## Design

- **Config**: two optional slots, `stat3` and `stat4`, in the compact
  `CardViewConfig`. An empty slot is missing from `slots`, so a layout saved
  earlier needs no migration. They are saved in a `view_configs` row of their
  own, under the view key `compact_optional_stats`. An older app lists every
  entry of `slots` in its settings, and saves the compact layout whole without
  what it does not know, which would empty the slots on every synced device. A
  view key it does not know, it leaves alone.
- **Line 2** is a widget of its own, `CompactDiveStatLine`. It keeps the rules
  the tile had: the badges' "+N" width is reserved first, the stats share the
  rest and ellipsize only when it is too small.
- **How many fit** is worked out from a sample value per field
  (`compactStatSampleValue`), formatted in the diver's units, plus room for a
  "+2" badge. No value of the dive itself is part of it. All rows of a list
  have the same width, so they all come to the same number.
- **Settings**: `CompactOptionalStatsSection` under the four fixed slots of the
  compact view, each a field or "Empty", with a line that says the stats only
  appear where there is room.

- **Loading**: a field `DiveSummary` lacks (RMV, buddy) needs the full dives.
  A row tells the list how many optional stats it shows
  (`CompactOptionalStatsShown`), and the list loads the dives only while such a
  stat is on screen. The global search never loads them, so its rows leave
  those stats out (`DiveListItem.loadsFullDives`).

## Decisions

1. **Sample values, not the widest value in the list.** The list loads in
   pages, so the widest loaded value changes while scrolling, and a stat would
   come and go. A dive with unusually long values keeps all its stats; the
   widest of them is ellipsized.
2. **The badges fold before a stat is hidden.** They already fold to "+N" and
   list the hidden types in a tooltip. A stat the diver picked is worth more
   than a badge spelled out. The "+N" itself always keeps its room.
3. **Room for a badge is reserved even when a dive has none.** Otherwise the
   number of stats would depend on the dive.
4. **Stat 4 goes first, even when it is narrower than stat 3.** One order is
   easier to predict than the best use of every pixel.
5. **A text field counts as fourteen letters.** Names and gas mixes have no
   typical length. Longer ones are ellipsized.
6. **Forced line height for the optional stats.** A name in another script or
   an emoji could otherwise make its row a little taller.

## Out of scope

The compact views of the other lists, and more than four stats.
