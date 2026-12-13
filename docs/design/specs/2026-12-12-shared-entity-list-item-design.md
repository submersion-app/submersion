# One shared list item for every entity list

Issue: #5542. Release: v1.8.9. Status: approved, revised.

## Revision

The first approved version of this spec replaced every list's cards with one
flat, divider-separated row built from slots. It was built and reviewed, and
then rejected on sight: the maintainer prefers the cards as they are in
production and asked that the lists look exactly as they do today, in every
list and every view mode.

This revision keeps the goal of one shared widget and drops the change of
look. The flat-row design, its slot API and its per-list builders are gone
from the branch.

## Intent

Each entity list (dives, sites, trips, buddies, dive centers, equipment,
equipment sets, certifications, courses, tracks) built its own row frame:
the card with its margins and highlight fill, the ink and its shape, the
semantics node, and in dense mode the flat row with its hairline divider.
Those frames were copied by hand from list to list, so a fix to one had to be
repeated in up to twenty files, and they had begun to drift (some ink
followed the theme's card shape, most a fixed 12 px radius).

The goal is one widget that draws every list's row frame, while each list
keeps the content it shows today.

## Goals

- Every entity list row, in detailed, compact and dense mode, is framed by
  `EntityListItem` (`lib/shared/widgets/entity_list_item.dart`).
- Nothing a user can see changes. Every list, every mode, selected, checked
  and in selection mode, in light, dark and Console, renders pixel for pixel
  as it did before.
- The semantics of every row stay as they were.
- A guard test keeps new list rows on the shared frame.

## Non-goals

- Any change of look. The content of each row (leading, title, stats,
  badges, trailing) stays in its list, as it is.
- Table mode (`ListViewMode.table`).
- The species list, whose rows are bare ListTiles without a card or divider
  in production; it has no frame to share.

## Approaches

1. **Shared frame, per-list content (chosen).** One widget owns the three
   frames production draws (detailed card, compact card, dense row); each
   list passes its existing content as the child. The look cannot change,
   because the content is untouched and the frame is proven identical.
2. **Slot widget with per-list style knobs.** Rebuild each list's content
   from slots, with enough options to reproduce every list's own layout.
   Rejected: the content differs too much between lists (fixed-width dense
   columns, map and photo backgrounds, ListTile rows); the knobs would grow
   into a second copy of every layout.
3. **Revert and close.** Rejected: leaves the duplicated frames in place.

## Design

`EntityListItem` takes a `child` and an `EntityListItemLayout`:

| Layout   | Frame                                                          |
| -------- | -------------------------------------------------------------- |
| detailed | Card, margin 16 by 4, content padded 12                         |
| compact  | Card, margin 16 by 2, content padded 10                         |
| dense    | flat row, hairline `outlineVariant` divider, padded 16 by 10    |

Options cover what lists legitimately vary: `color` (highlight and checked
fills), `margin` and `padding` overrides, `clipBehavior` (photo and map
backgrounds, the upcoming trip stripe), `onTap` / `onDoubleTap` /
`onLongPress`, `semanticsLabel` and `selected`, `addSemantics` (for rows whose
semantics live elsewhere), `ownsInk` (false for ListTile rows, which draw
their own ink and keep their own semantics node, labelled from outside the
card), and `wrapInk` (a decoration between frame and ink, used for the
upcoming trip stripe).

The ink of every card takes the theme's card shape, falling back to 12 px
corners. Before, most hand-rolled cards gave the ink a fixed 12 px radius;
the two differ only in the splash shape under a preset with other corners,
never at rest.

`RecordListCard`, the earlier shared card that only dives and tracks used, is
folded into `EntityListItem`. `RecordCardColors` and
`recordCardSelectionFill` stay in `record_list_card.dart`.

## Verification

- `test/shared/widgets/entity_list_item_test.dart` pins the frames, the
  defaults, the taps and the semantics, including that a ListTile row reads
  exactly as the old labelled-card shape did.
- `test/shared/widgets/entity_list_item_adoption_test.dart` fails if a list
  row file builds its own Card or its own dense divider.
- A throwaway golden harness rendered 29 screens from production first
  (every list in every mode, selected, checked, selection mode, dark,
  Console, desktop width) and then from this branch: all 29 match pixel for
  pixel. A one-pixel change to the dense padding fails three of them, so the
  comparison is live.
