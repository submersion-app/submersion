# Telling same-named gear apart in service alerts (issue #5622)

## Problem

A diver who owns several items with the same name (five cylinders all
called "HP100") sees service alerts that cannot be told apart: the Home
"Gear service" panel lists "HP100 - Overdue" four times. The panel also
never says which service is due, so a cylinder overdue for its hydro test
and one overdue for its visual inspection read the same.

## Scope

1. **Identify same-named gear.** Where a service alert names an item whose
   name another active item shares, the name gets a short identifier.
   Items with a unique name keep their plain name.
2. **Say which service is due.** The Gear service panel and the Coming due
   panel name the service type of the clock their row stands for.
3. **One helper for every alert surface.** The same label everywhere an
   item is named for its service:
   - Home: Gear service panel, Coming due panel, gear status light
   - Trip: the gear alert sheet's title (its rows already name only the
     clock, never the item)
   - Equipment: the "Service due" section of the summary pane
4. **Layout.** The label stays on one line and truncates from the end, so
   the least important part (the service type) is the first to go and the
   value column (Overdue, days left) is never cut.

## Design

### `gearDisplayNames(items)`

A pure function in `lib/features/equipment/domain/services/` that maps
each item id to the name an alert shows:

- Items are grouped by name, trimmed and case-insensitive.
- An item with the diver's own **Identifier** attribute (the mark written
  on the item, issue #1549) always shows it after its name.
- Otherwise a group of one keeps its name unchanged.
- In a group of several, each item takes the first identifier that is
  unique inside the group:
  1. its Identifier attribute;
  2. its serial number;
  3. its brand and model, when they are set;
  4. otherwise a number, `#1`, `#2`, ... given only to the items that
     fall back to it, in order of creation time, then id, and skipping a
     number another item is actually named (`HP100 #2`).
- The result reads `HP100 · 4711`, `HP100 · Faber 12L`, `HP100 #2`.

The context is every active item (`activeEquipmentClocksProvider`, which
lists active gear with or without a schedule), not only the items shown,
so a name is disambiguated even when only one of the namesakes is due.

`gearDisplayNamesProvider` exposes the map to widgets (trip gear sheet,
equipment summary). It reads `activeEquipmentProvider`, the same items
without the clock evaluation, since the trip page otherwise evaluates only
the packed gear (PR review). The Home data functions, which already hold
the clocks, call the helper directly.

A unique name with an Identifier claims its label before any other label
is given out. An item whose plain name reads the same as such a label
(`HP100 · P1` beside an `HP100` marked P1) is told apart as a namesake
would be (`HP100 · P1 · 9`, else `HP100 · P1 #1`), so no two items share a
label (PR review).

### Service type

`GearServiceBar` and `ComingDueItem` (gear rows) carry the kind name of
the clock they stand for. The panels append it to the label:
`HP100 · 4711 · Hydro`.

## Decisions

| Question | Chosen | Rejected | Why |
|---|---|---|---|
| Always add an identifier, or only on a name clash? | Only on a clash (the diver's own Identifier excepted, see below) | Always | Unique names are the common case; a serial on every row is noise and costs width on a phone. |
| Which identifier first? | The diver's Identifier attribute, then serial, then brand/model, then ordinal | Serial first; tags (as the issue suggests) | The issue's reporter writes their own mark on each cylinder and records it in the Identifier field (PR review); a serial is hard to read off a cylinder. Tags are shared labels and often the same on all namesakes. |
| Unique per field or across fields? | Across Identifier, serial and make together, and every rendered label is reserved | Counted per field | Per field, an Identifier `P1` and another namesake's serial `P1` both looked unique and rendered the same label (PR review). |
| Show the Identifier on a unique name too? | Yes | Only on a name clash | The diver set it to tell the item apart, and the gear lists already show it; an alert should name the item the same way. |
| Clash context | All active gear | Only the rows shown | A single due HP100 among five would otherwise read as plain "HP100". |
| What if serial and brand/model are both missing or equal? | `#n` by creation order | Item id fragment | A short ordinal is readable; an id fragment is not. Creation order keeps it stable. |
| Where does the service type go? | End of the label | In the value column | The value column holds the overdue/remaining text, which must never be cut; the label truncates from the end, so the type goes first on a narrow phone. |
| Service type in the status light? | No | Yes | The light is a short chip; its tap opens the item. Only the name is disambiguated there. |
| Service type in the trip list and summary? | Already shown | - | Their subtitle names the service type today. |
| How stable is a number? | Stable across restarts, not across retiring a namesake | A stored number | Numbering active gear only needs no schema change; serial and make come first precisely because they do not move. |
| Retired gear in the trip sheet? | Plain name | Compare against retired gear too | Alerts exist only for active gear; the sheet title of a retired item is the rare case. |
| New localized strings? | None | "S/N" prefix | The separator `·` and `#n` read the same in every language, and the serial alone is recognisable next to the name. |

## Tests

- Helper: unique names untouched; serial, brand/model and ordinal
  fallback; case/whitespace-insensitive grouping; ordinal ordering stable;
  partially unique groups.
- Home data: bars, coming-due items and status-light gauges use the
  disambiguated name and carry the service type.
- Widgets: the equipment summary shows the disambiguated title; Home
  panels show the service type in the row label.
