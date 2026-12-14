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
- The semantics of every row stay as they were, except the deliberate
  changes listed under Design.
- A guard test keeps new list rows on the shared frame.

## Non-goals

- Any change of look beyond those listed under Design. The content of
  each row (leading, title, stats, badges, trailing) stays in its list.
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

After the pixel-matched rework landed, the maintainer asked for these
deliberate changes of look, and code review added the fixes after them; they
are the only changes a user can see in this PR (the first covers both
equipment card sizes):

- The detailed equipment card drops its `ListTile` and lays out like the
  dive, site and buddy cards: a semibold `titleMedium` name, the 12 dp
  padding and gap, the type at the end of the name line and the one badge
  (service, condition, firmware, status or place) at the end of the line
  under it. Tags, assembly chips and the owner chip sit below, in line with
  the name. The card still reads as one semantics node. Compact mode, which
  reused the detailed card, gets its own `CompactEquipmentListTile` laid out
  like the compact site and dive cards: the compact frame, no avatar, a
  one-line semibold `bodyMedium` name with the type at its end, and the
  detail with the badge at its end below. Like the other compact cards it
  shows no tags or chips; in place of the owner chip, another profile's
  shared gear shows a small person icon after the name, as a compact site
  card shows its shared icon, with the owner's name in a tooltip and read
  out. The dense equipment row shows the same icon after the name. Both cards take their line ends from `equipmentEndLabels`, read as
  one button node, and announce the open item as selected.
- A buddy card with no subtitle (no email) moves its stat line up under the
  name, so it leaves no blank line.
- A buddy's flag follows the name, as on a trip card, in place of the badge
  on the avatar (issue #5001's placement). A long name wraps with the flag
  on its last line, and the title stops at three lines, since the title
  slot can show any field, a note included.

Fixes from code review:

- Global search lists equipment with the compact card, like its other
  kinds' rows, rather than the new detailed card.
- The compact dive center card counts dives from the translations ("1 dive",
  not "1 dives"), a bug already on main.
- The detailed dive center card reads as one button node with its text, as
  the compact and dense center rows do.
- Every row announces the open record as selected: the compact and dense
  rows of every list and the dive cards now pass the same flag that drives
  their highlight fill, as the detailed cards and the compact site and buddy
  rows already did.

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
