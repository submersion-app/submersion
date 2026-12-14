# Hold a card on a locked record page to edit it

Issue: #5746. Builds on #5742 (hold a list row to edit it: `HoldToEdit`,
`ChargeHaptics`).

## Goal

On a locked record page, holding a card unlocks the page and opens that card
in edit mode, with the same charging circle and haptics as the list rows.
Today it takes two steps: the lock, then the card's pencil.

## Design

### Where

`RecordCardFrame` wraps every editable card on every record page (dive, site,
trip, equipment and sets, gear and cylinder passports, buddy, certification,
course, dive center, species, document, GPS and underwater track). Cards
without an editor (calculated or imported ones such as deco status or tissue
loading) are not framed and get nothing.

The frame wraps its read child in `HoldToEdit`, in every state, so unlocking
never remounts the child (the frame's own promise). `onEdit` is set only while
the page is locked and can be unlocked; on an unlocked page the pencil stays
the way, and an open card shows its editor in place of the child.

### Unlock, then open the card

The controller cannot unlock by itself: `unlock` needs the stored record,
which only the page holds. `RecordEditController` gains a hook the page sets,
`unlockRequest`, with the same body as the lock's shortcut (`storedForUnlock`,
`shownRecord`, and no unlock on a joined, creating or read-only page), and
`unlockAndOpen(cardId)`, which runs it and, once unlocked, opens the card.
`unlock` sets the sitting synchronously, so the card opens in the same call,
as the trip page already does for its plan row.

### The hold beside other long presses

Many cards hold elements with a long press of their own: copyable rows (serial
numbers, card numbers, a site's or a dive center's contact), the profile's
scrub cursor, the media grid's moment marking, a signature viewer, and every
`FlutterMap`, which registers a long press whatever its options.

The card's hold starts after 600 ms instead of the list rows' 300 ms. Flutter
settles competing long presses by time, and those elements accept theirs at
the default 500 ms, so a press on them keeps doing what it does today, while a
press anywhere else on the card charges the circle. No list of exceptions to
keep up to date: a card that gains such an element later keeps it working.

## Decisions

1. **The whole card, and its own long presses win.** The issue's plan was the
   title row only on cards with such a gesture. Many record pages build their
   own title rows rather than `RecordCardHeader`, so a title-row hold would
   miss most of them; the later start gives the same result everywhere: the
   element with its own gesture keeps it, the rest of the card holds.
   Rejected: a per-card list of exceptions, which goes stale.
2. **600 ms before the circle.** Long enough to lose to the 500 ms defaults,
   short enough to stay a shortcut (1.4 s in all with the fill).
3. **A hook on the controller,** set by the page, rather than looking the page
   up in the shortcut registry, which only knows the page in view and could
   pick the wrong one when a pane and a page show records side by side.
4. **Nothing changes on an unlocked page.** The pencil opens a card there; a
   hold would add a second way that does the same.
5. **Over a map the hold does nothing.** `FlutterMap` takes every long press.
   The map is part of the card; the title row and the rest of the card hold.
