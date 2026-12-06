# New buddy from a picker search (issue #1987)

## Intent

A diver searches a buddy picker for a name, finds nothing, and taps "Add New
Buddy". Today the new-buddy page opens with an empty Name, so the diver types
the name a second time, and after saving still has to find and tap the new
buddy in the picker to put them on the dive. This is the buddy counterpart of
#1501 (site picker, PR #2988).

## Goals

- The new-buddy page opens with the picker's search text in Name.
- In the dive edit picker, the buddy just created goes onto the dive, through
  the same role step as tapping any buddy.

## Non-goals

- No change to the button label ("Add New Buddy").
- No change to the buddy list page's query search (a different feature).
- The media people-tag picker already fills its inline name from the search;
  it is left as it is.

## Behaviour

1. **Name prefill.** In the dive edit "Select Buddies" sheet (also used by bulk
   dive edit) and the equipment location "Pick buddy" sheet, "Add New Buddy"
   passes the trimmed search text as the new buddy's name whenever the search
   field has text, not only when nothing matched, as the site picker does. An
   empty search opens a blank form, as today. The text is read from the field
   itself, not from the debounced query, so a fast type-then-tap carries the
   whole name.
2. **Prefill is a change.** The name goes through `NewBuddySeed`, as Import
   from contacts' does, so it is an edit: cancelling the untouched form asks
   "Discard changes?". This matches sites since the #4527 editor rework.
3. **Auto-add (dive edit sheet only).** When the new-buddy page pops a created
   buddy, the sheet opens the role selector for that buddy ("Select role for
   <name>"), exactly as tapping an unselected row does. Choosing adds the buddy
   with that role (Buddy when the choice is empty). Dismissing it leaves the
   buddy created but not on the dive. The search is cleared so the full list
   shows, with the new buddy checked when added.
4. The equipment location sheet already returns the created buddy as its pick;
   only the prefill changes there.

## Approaches considered

- **Seed through the existing `NewBuddySeed` route extra (chosen).** The
  new-buddy page already reads it for Import from contacts; the pickers just
  pass it. A `NewBuddySeed.toRouteExtra()` builds the map so `openNewBuddy`
  and the pickers share one shape.
- **A separate `initialName` parameter on the page (rejected).** Duplicates
  the seed path and would need its own route plumbing.
- **Add as Buddy without asking (rejected by the maintainer).** Saves a tap
  but a guide or instructor would need untick and re-add to fix the role.

## Left to the builder

Test layout and naming; whether the auto-add awaits the invalidated buddy
list before opening the role sheet (it needs only the returned `Buddy` and
the dive roles).
