# Last Dive sort in the Select Buddies sheet

Issue: #6026. Size: a small change. Target release: v1.8.9.

## Intent

A dive usually has the same buddies as the dive before it: the second tank of
the day, or the next day of a trip. The Select Buddies sheet can only sort by
dive count or name, so a diver has to search for people they dived with an
hour ago. This adds an order that puts the most recent buddies at the top.

## Goals

- The person dived with most recently is the first row in the new order.
- Dive Count and Name keep working as they do now.
- The chosen order is still there the next time the app starts.

## Non-goals

- Changing the default. A diver who never opens the menu keeps Dive Count.
- Preselecting or suggesting buddies from the previous dive.
- Changing the main Buddies list, or its own saved sort.

## Behaviour

**Sort menu.** The button that flips between two sorts becomes a menu. The
button shows the current sort ("Sort: Last Dive"). The menu lists Dive Count,
Name and Last Dive with their icons, and marks the current one. Directions are
fixed: most dives first, A to Z, newest first.
Back, Escape or a tap outside closes only the menu, so the buddies picked so
far are kept.

**Last Dive order.** One flat list, newest first:

- Favorites are not pinned. They keep their star.
- The sections for the dive center's linked buddy groups (#5814) are left out.
- Buddies with no dives come last, A to Z. Ties are also A to Z.
- Each row shows the date of the last dive together where it otherwise shows
  the dive count, in the diver's date format. A buddy with no dives shows
  neither.
  Where large text on a phone would squeeze the name, the date goes under it.
- Search results follow the same order and show the same date.

"Last dive" goes by the date of the dive, not when it was logged. The query
already returns it, under the same scope as the dive count.

Dive Count and Name keep the favorites pin, the dive center sections and the
dive count on each row.

**Saved per diver.** The choice is saved for the active diver and syncs with
their other list arrangements. With nothing saved, or a value this build does
not know, the sheet opens on Dive Count.

## Approaches

Sort control:

- **Sort menu (chosen).** Fits long labels in all 11 languages. Two taps.
- Three buttons side by side. One tap, but long labels do not fit on a phone.
- The tap-to-cycle button with a third stop. Smallest change, but it hides that
  the third order exists.

Remembering the choice:

- **A column per diver, in `ListArrangements` (chosen).** Lasts across restarts
  and devices. Costs a schema step.
- Session only. No schema step, but it resets during a multi-day trip.
- Sharing the main list's saved sort was ruled out: the two start on different
  orders, so changing one would reorder the other.

## How it is built

- Reuse `BuddySortField.lastDive`, its sort code and its "Last Dive" label,
  which is already translated. The label matches the main Buddies list, so the
  issue's "Recent Buddies" wording is not used.
- The flat order has to be applied in two places: `pinFavoriteBuddiesToTop`
  sorts favorites first, and `buildBuddyPickerSections` gives them a section of
  their own.
- New nullable text column `diver_settings.buddy_picker_sort`, handled the same
  way as `buddy_list_sort`: the arrangement columns helper, the sync fact
  group, the conflict catalogue and its label in every language. Null means
  never changed. No existing row is rewritten.
- Schema: 477. Main is at 468 and open PRs claim up to 476. Renumbered on merge
  if main passes it.
- `buddy_picker.dart` is 938 lines, over the 800-line limit, so the menu goes
  in its own widget file.

## Testing

- Sort and sections: flat newest-first order with a favorite and a dive center
  group present, buddies without dives last, ties by name, and the other two
  sorts unchanged.
- Widget: the menu lists three sorts and marks the current one, picking one
  reorders the rows, rows show the date or the count to match, search keeps the
  order, and a long translation fits at phone width.
- Settings: the choice survives a reload, stays separate per diver and from the
  main list's sort, and an unknown stored value falls back to Dive Count.
- Migration from the previous schema version, plus the sync and conflict label
  coverage the other arrangement columns have.

## Left to the builder

The menu's exact spacing, and how the row's date is described to a screen
reader.
