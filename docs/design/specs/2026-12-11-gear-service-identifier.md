# Telling same-named gear apart in service alerts (issue #5622)

## Problem

A diver who owns several items with the same name (five cylinders all
called "HP100") sees service alerts that cannot be told apart: the Home
"Gear service" panel lists "HP100 - Overdue" four times. The panel also
never says which service is due, so a cylinder overdue for its hydro test
and one overdue for its visual inspection read the same.

## Scope

1. **Identify same-named gear.** Where a service alert names an item whose
   name another active item shares, the alert adds the details that tell
   it apart.
   Items with a unique name keep their plain name.
2. **Say which service is due.** The Gear service panel and the Coming due
   panel name the service type of the clock their row stands for.
3. **One helper for every alert surface.** The same label everywhere an
   item is named for its service:
   - Home: Gear service panel, Coming due panel, gear status light
   - Trip: the gear alert sheet's title (its rows already name only the
     clock, never the item)
   - Equipment: the "Service due" section of the summary pane
4. **Layout.** What tells same-named gear apart sits on a line of its own
   under the name, so a long name never cuts it off, and the value column
   (Overdue, days left) is never cut.

## Design

### `gearDisplayNames(items)`

A pure function in `lib/features/equipment/domain/services/` that maps
each item id to a `GearAlertName`: the item's name and a list of marks.
The marks are data, not text (`GearIdentifierMark`, `GearSerialMark`,
`GearSizeMark`, `GearPurchasedMark`), so the widget that draws them words
them in the app's language and the diver's date format.

- An item with the diver's own **Identifier** attribute (the mark written
  on the item, issue #1549) always carries it, shown as written.
- Items are grouped by name (trimmed, case ignored) and their marks so
  far. Items that still read the same as another gain the first detail
  that differs between them, in the equipment list's order: serial number,
  then size, then purchase date. The groups are formed again before each
  detail, so items a detail did not separate move on to the next.
- Items are compared as they read on one line, not by name alone, so an
  item named `HP100 · P1` and an `HP100` marked P1 count as alike and gain
  the next detail that differs (PR review).
- Items alike in every detail stay alike, as they do in the list. There is
  no counter.
- The second line reads `P2`, `S/N 4711`, `12 L` or `Bought 3 Mar 2024`,
  joined with ` · ` when an item gains more than one.

This mirrors `buildEquipmentRowLabels` (issue #1549), so an alert names an
item by the same details as the equipment list row it opens.

The context is every active item, not only the items shown, so a name is
disambiguated even when only one of the namesakes is due.
`gearDisplayNamesProvider` exposes the map to widgets (trip gear sheet,
equipment summary) and reads `activeEquipmentProvider`: the same items
without the clock evaluation, since the trip page otherwise evaluates only
the packed gear (PR review). The Home data functions, which already hold
the clocks, call the helper directly.

### Layout

The marks go on a line of their own under the name, so a long name can
never cut them off:

- Gear service and Coming due rows: name on the first line; marks and the
  service type on the second (`S/N 4711 · Hydro`). A row with no marks
  keeps one line and names the service after the item (`Reg · Annual`).
- Equipment summary: the marks lead the row's subtitle.
- Trip gear sheet: the marks sit under the title.
- Gear status light: a chip has one line, cut from its end, so it names
  only the diver's Identifier after the item (`HP100 · P2 service
  overdue`). A serial or a date would push "overdue" out of sight on a
  phone (review); the chip opens the item.

The name line is cut from its end; the value column (Overdue, days left)
is never cut. On the second line the marks are never cut either
(`GearMarksLine`): the service type gives way first, and marks longer than
the whole line wrap onto another, since a serial often differs only in its
last characters (review).

The Home panels clip what they cannot hold; their rows go through
`HomeWholeRows`, which leaves out a row the panel cannot show whole instead
of cutting it, so a cut never falls between a name and the line that tells
it apart. A row left out is not painted, hit, read or reachable with Tab,
and the list is only as tall as the rows it shows, so a short panel still
closes up around them (review).

## Decisions

| Question | Chosen | Rejected | Why |
|---|---|---|---|
| Always add a detail, or only on a name clash? | Only on a clash (the diver's own Identifier excepted) | Always | Unique names are the common case; a serial on every row is noise. |
| Show the Identifier on a unique name too? | Yes, as written | Only on a clash; with the list's "ID" prefix | The diver set it to tell the item apart (the issue's reporter writes it on each cylinder). Kept bare, as agreed in the PR. |
| Which details after the Identifier? | Serial, size, purchase date, as the equipment list | Brand and model, then a number | An alert must match the list row it opens. A number appeared nowhere else and changed when a namesake was retired (review). |
| Items alike in every detail? | Stay alike | `#n` by creation order | As in the list: a counter is not stable from one list to the next. |
| Compared per field or across fields? | Per field, Identifier always kept | Across fields | Across fields, a namesake's serial equal to an item's Identifier dropped the Identifier although the two never read the same (review). |
| Where do the marks go? | A line of their own | End of a one-line label | A one-line label cut from the end lost the serial digits that tell two cylinders apart on a phone (review). |
| Wording | The list's strings (`S/N {serial}`, `Bought {date}`) | Bare serial and `#n` | The app ships in 12 languages; hard-coded text read wrongly outside English (review). |
| Clash context | All active gear | Only the rows shown | A single due HP100 among five would otherwise read as plain "HP100". |
| Retired gear in the trip sheet? | Name and Identifier only | Compare against retired gear too | Alerts exist only for active gear; the sheet title of a retired item is the rare case. |

## Tests

- Helper: unique names untouched; Identifier always kept; serial, size and
  purchase date in turn; items alike in every detail stay alike;
  case/whitespace-insensitive grouping.
- Home data: bars, coming-due items and status-light gauges carry the
  marks and the service type.
- Widgets: Gear service and Coming due rows draw the marks on their own
  line, which a long name does not cut; the equipment summary and the trip
  sheet show them under the name.
