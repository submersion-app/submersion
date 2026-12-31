# Equipment ownership end date (issue #5588)

## Problem

An item has a purchase date but no date it left the diver's hands. The
detail page and the Details editor show "Owned For" as purchase date to
today, whatever the status, so gear retired or sold long ago reads as owned
for twenty years. Setting the status to Retired or Sold changes nothing.

## Goal

- Record when an item was retired, sold or lost.
- "Owned For" runs from the purchase to that date once the item is gone.
- Gone without a date: show no ownership time rather than a wrong one.

## Design

### Storage: a curated date attribute

`ownership_end_date`, `AttributeKind.date` (unix milliseconds in
`value_num`), in a new `AttributeGroup.ownership`, present for every
equipment type. No new column.

Attributes already travel through sync (`equipmentAttributes`), CSV export
and import (catalogue driven), UDDF, agent access and the conflict screens.
A column would touch some 40 files (every export, import and the agent
rules) for the same result.

The new group is rendered by no generic attribute section: the Details
editor draws the field itself, under the status, because its label and its
presence follow the status.

### Which statuses end ownership

`retired`, `sold` and `lost`, read through `effectiveStatus`, so a legacy
row retired by `is_active` alone counts. `loaned` is still owned; `wanted`
was never owned.

Entity:

- `ownershipEndDate`: the attribute, or null.
- `hasEndedOwnership`: the effective status is one of the three.
- `ownershipDuration`:
  - no purchase date: null (as today)
  - owned: purchase to now (as today)
  - ended with an end date on or after the purchase: purchase to end
  - ended without an end date, or with one before the purchase: null

### Editor

Under the status dropdown, for an ending status only, a date field labelled
by the status: "Retired on", "Sold on", "Lost on". Clearable, capped at
today.

On a status change (`gearOwnershipEndAfterStatus`):

- to an ending status with no date: today, which the diver can change; a
  date already there (Retired to Sold) stays.
- to any other status: the date is cleared, so a reactivated item does not
  carry a stale end into a later retirement.

### Detail page

A row under Status with the same label and the date, for an ended item
with a date. "Owned For" follows the entity.

### Repository shortcuts

- `retireEquipment` (list bulk action, part replacement) stamps today when
  the item has no end date yet.
- `reactivateEquipment` deletes the end date when it clears a terminal
  status.

Both write the attribute row and stage it for sync, like `saveAttributes`.

### Imports

divelogs.de's gear carries `discarddate`; it already decides the Retired
status and now also fills the end date. The other importers (Diving Log,
MacDive) have only an inactive flag: no date, so "Owned For" is hidden for
those items until the diver enters one.

## Decisions

1. **Attribute, not column.** A column would match `purchase_date`, but
   costs a migration and changes to every export, import, sync and agent
   path. The attribute rides on all of them. Rejected: a new column.
2. **One date for three statuses**, labelled per status, rather than
   separate sold/retired/lost dates. An item leaves the kit once; a Retired
   item later sold keeps one meaningful date, which the diver corrects.
   Rejected: one key per status.
3. **Lost ends ownership.** For "how long did I have it", lost gear is gone
   as surely as sold gear. Rejected: lost counts as owned.
4. **Hide "Owned For" without an end date** for gone items. Showing
   purchase-to-today is exactly the wrong number the issue reports.
   Rejected: keep the old figure.
5. **Prefill today in the editor and in `retireEquipment`.** Most status
   changes happen when the item leaves, and the field sits right under the
   status where a wrong guess is seen and fixed. Rejected: leave it blank,
   which hides "Owned For" for every newly retired item.
6. **Leaving an ending status clears the date**, in the editor and on
   reactivation. Rejected: keep it hidden, which would resurface a stale
   date on the next retirement because prefill only fills a blank.
   Flipping Retired to Active and back in one sitting restores the
   stored date rather than today's.
12. **Retire and reactivate are one transaction each**, so the date is
    never written without the status change staged for sync. Retiring an
    id that no longer exists writes nothing.
7. **Agent-access status changes follow the same rule** as the editor
   (`withOwnershipEndAfterStatus`), unless the agent writes the attributes
   itself, which then wins. The location-move status offer
   (`setStatusForMany`) clears the date too, since it only ever sets a
   status of gear in hand. Rejected: leave those paths alone, which let a
   stale date survive into a later retirement.
8. **A clone keeps the end date**, as it keeps the purchase date and the
   status. Rejected: drop it, which would leave a retired clone
   undated.
9. **Cost and idle reports unchanged.** They read only purchase dates and
   exclude gone gear already.
10. **Only a status change prefills, never opening the editor.** An old
    retired item opened without a date would otherwise turn the sitting
    dirty and save today as its end. Rejected: fill on open.
11. **The prefill is today's calendar date** (local midnight), as the date
    picker stores it, so the field and the row read one day and a later
    pick of the same day is not a change.

## Tests

- Entity: duration for owned, ended with date, ended without date, end
  before purchase, legacy inactive row, loaned and lost.
- Catalogue: the key is a date key, in every type, in the ownership group,
  labelled.
- Status helper: prefill, keep, clear.
- Editor: field only for ending statuses, label per status, prefill and
  clear through the dropdown, "Owned For" follows.
- Detail page: end row and duration.
- Repository: retire stamps once and keeps an existing date; reactivate
  clears it.
- divelogs import: `discarddate` becomes the end date.
