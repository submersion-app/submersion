# Log a service on an unlocked equipment page

Refs #4974. Release v1.8.8.

## Intent

Logging a service is the most common equipment action. Since unified editing
(#4527, phase 3) it takes four steps on an item page: unlock the page, open the
Service history card with its pencil, tap Add, then Save. Unlocking the page
should be enough; opening a card's editor on top of that is a step the diver
should not need just to add a record.

## Goals

- While an item page is unlocked, the closed Service history card offers Add.
- While an item page is unlocked, each clock row on the closed Service clocks
  card offers Log, which logs a service of that clock's kind.

## Non-goals

- Logging from a locked page (#4974's options A and B). #4974 stays open.
- Editing or deleting existing service records, or editing, pausing, resuming
  or removing clocks, without opening the card. Those stay behind the pencil.
- Any other add-only action (check-ins and so on).

## Anti-goals

- A shortcut that writes at once. Nothing is written until the page's Save,
  as everywhere else in the sitting.

## Approaches

1. **Hold into the sitting the closed card already shows (picked).** The page
   passes its sitting to the closed cards as `shown:` so they can draw held
   changes. Add and Log hold the new record into that sitting with
   `holdServiceRecord`, through the same dialogs the open cards use. Save,
   Cancel, the changed dot and the History entry work unchanged.
2. **Add opens the card, then the dialog.** Rejected by Eric: the card should
   stay closed.
3. **Write at once from the closed card.** Rejected: it breaks the sitting's
   all-or-nothing Save; that is #4974's question, not this one.

## Design

- **When:** only while the page is unlocked (a live sitting is passed as
  `shown`), and only once that sitting has read the item's service records
  (`gearItemServiceRecordsList.current(sitting) != null`), the same gate the
  open card's Add and the clock editor's Log service use. A locked page shows
  neither.
- **Service history, closed card:** the header shows Add beside the pencil. The
  dialog's Save holds the record; the card stays closed, the new row shows at
  once, and the card title takes the changed dot. Page Save writes it; Cancel
  drops it.
- **Service clocks, closed card:** each clock row (evaluated, unconfigured and
  paused alike, as in the open editor) has a wrench icon button at its end,
  tooltip "Log service", that opens
  `showLogServiceDialog` with that clock's service kind and holds the record.
  The row's verdict follows the held record before Save, as the closed card
  already evaluates held records.
- **Layout:** the icon sits within the height the row's lines already take,
  so unlocking moves and resizes nothing, as unified editing requires. Two
  earlier layouts were dropped: a labelled trailing button broke long German
  kind names mid-word at 360 wide, and a labelled button under the dates grew
  the card by about 40 dp per clock on unlock. Eric picked the icon.
- **Gear passport page:** it hosts the same Service clocks card with its own
  sitting, so its rows get Log while that page is unlocked.

## Left to the builder

- How the closed cards learn the sitting is live (not frozen or disposed).
