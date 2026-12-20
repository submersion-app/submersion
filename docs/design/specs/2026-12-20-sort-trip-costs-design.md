# Sort trip costs by date (issue #5986)

## Intent

A trip's Costs tab lists its cost lines in the order they were entered,
which makes a long list hard to read. The lines should follow a fixed,
predictable order: what is still to pay first, then what was paid, newest
first, with names in alphabetical order where dates tie.

## Goals

- One fixed order for the cost lines on the Costs tab, the same whether the
  page is reading or in an unsaved edit.
- A line that is added, renamed or marked paid moves to its place at once.

## Non-goals

- No sort control or user-chosen order.
- No due date for planned lines (considered and set aside).
- The read-only fills and dive rows keep their place after the lines.
- The agent-access listing of cost lines keeps its stored order.

## The order

1. Planned lines, alphabetical by the title the row shows.
2. Paid lines with a `paidOn` date, newest date first; lines on the same
   date alphabetical by title.
3. Paid lines with no date (older data, agent writes), alphabetical.
4. Any remaining tie: earlier `createdAt` first, then `id`, so the order is
   total and never shifts between rebuilds.

Alphabetical means the app's case- and accent-folded comparison
(`lib/core/text/text_sort.dart`). The title is the line's trimmed
description, or the localised cost-kind name when the description is blank.
Side-trip lines sort among the trip's own lines.

## Approaches

- **Sort in `buildTripCostSummary` (chosen).** The tab is its only caller
  and passes both stored and in-sitting lines, so one rule covers reading
  and editing. The tab supplies a `titleOf` function so the domain layer
  stays free of l10n while sorting by what the row shows.
- **SQL `ORDER BY` (rejected).** Unsaved sitting edits never pass through the
  query, so new or just-paid lines would sit out of place until Save, and the
  query cannot see the localised title.
- **Persist `sort_order` on save (rejected).** Stores an order derivable from
  the data, adds a synced write per edit, and still misses unsaved lines.

## Left to the builder

- Where the comparator lives (a small domain service beside the summary is
  fine) and its exact signature.
