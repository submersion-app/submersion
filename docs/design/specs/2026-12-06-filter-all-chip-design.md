# "All" chip on multi-select filter rows (issue #2028)

## Intent

A diver who has ticked several chips in a filter row (site types, tags,
water type and so on) has no one-tap way back to "no filter on this row":
they untick each chip in turn. The site filter's Difficulty row already
leads with a chip that means "don't filter"; the issue asks for the same on
every list in the filters.

## Goals

- Every multi-select chip row inside a filter sheet leads with an "All" chip.
- "All" is shown selected while the row has nothing picked; tapping it
  clears the row in one tap.

## Non-goals

- A "select every chip" action. In these rows an empty selection already
  means "show everything", and ticking every chip is a stricter filter
  (it hides items with no value on that axis). Option B, which offered it,
  was considered and declined.
- A separate "None" chip: with nothing ticked the row is already unfiltered,
  so "None" and "All" would do the same thing.
- Single-select rows (Difficulty, Library, media type, equipment status),
  which already have their own "Any"/"All" chip, and the dive type
  dropdown, which already has "All types".
- Rows outside filter sheets: the documents page tag row, the log viewer's
  category bar, the Connections panel.

## Anti-goals

- Changing what any filter matches. The chip only clears the row's existing
  state; no repository, provider or filter-state change.

## Approaches

1. **Shared `AllFilterChip` widget (chosen).** A small widget in
   `lib/shared/widgets/` placed first in each row's `Wrap`: selected when the
   row is clear, tapping it calls the row's own clear callback. Each row keeps
   its own chips (tag colour dots, "Not recorded" chips, favourites order).
2. **Shared `MultiSelectChipRow<T>` drawing the whole row.** Most uniform, but
   the rows differ too much (avatars, synthetic chips, keyed state); a large
   refactor that makes rows harder to change.
3. **Inline `FilterChip` per row.** No new widget, but the label and select
   logic copied fifteen times and free to drift.

The user chose approach 1.

## Design

`AllFilterChip({required bool selected, required VoidCallback onClear})`:
a `FilterChip` labelled with a new shared l10n string "All". `onSelected`
calls `onClear` only when the chip is being selected (tapping it while
already selected does nothing, so it cannot be unticked into a meaningless
state).

Rows (16), each gaining the chip as its first child:

| Sheet | Rows |
| --- | --- |
| Site filter | Site type, Tags |
| Dive Refine | Weekdays, Water type, My role, Tags, Tank configuration, Tank extras, Equipment |
| Equipment filter | Tags, each choice attribute row, Location |
| Media library filter | Tags, Attachment kind |
| Pre-dive session filter | Checklist, Status |

Calls (user may correct):

- Label is one new shared string "All" used in every row; Difficulty's
  English "Any" is left as it is.
- On rows with an extra "unset" chip ("Not recorded" water type, "No role",
  "No location"), "All" is selected only when that chip is off too, and
  tapping it clears that chip as well: "All" means this row does not filter.

## Left to the builder

- The exact clear expression per row, using each row's existing state and
  copyWith/clear flags.
- Test placement: one widget test for `AllFilterChip`, plus a test per sheet
  that the chip is first, selected when clear, and clears a populated row.
