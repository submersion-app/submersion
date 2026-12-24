# Seacraft ENC: the console's settings and plan, and source names on update

Issues #5920 and #5921. Builds on
[2026-12-09-seacraft-enc-ble-import-design.md](2026-12-09-seacraft-enc-ble-import-design.md).

## Overview

Two follow-ups to the Seacraft ENC import:

1. **#5920, source names.** A route's stored name (`sourceRef`) tells where
   the route came from. Updating a route through the import review or the dive
   edit page kept the old name, or turned a CSV's name into `... NNN.DAT`
   (D25 of the earlier spec), while "Update from file" took the new file's
   name. One rule now holds on every path: the stored name is the name of the
   source the route was last written from.
2. **#5921, the `.T` file.** The console's settings and the dive plan it was
   driven with are kept in every bundle since #5591 but shown nowhere. The
   route page gets a card with the settings and the plan's waypoints, and the
   route map draws the planned course.

The anchor logic does not change.

## The `.T` file

```text
@@@1790000000 - MODE:M-P
CALIB:  12d, 95.0%, 48.0uT
DECL=+2.5
DEV=+0.0
LOG:  EXT, 1550 pp100m
INST.ANGLE=-30.0
Target:
SEL 1
PLAN:
@Reef_Tour
#3
$47.0000000 8.0000000 0
50 20 0 Buoy
120 -40 0 Wreck
200 10 0 Exit
##END
```

Read per line, as the settings parser does today, plus:

- `@@@<unix seconds>` at the start of the first line: when the plan was loaded
  onto the console. Older recordings have no such prefix.
- In the plan: `@<name>`, `#<count>`, the `$<lat> <lon> <z>` start point and
  one line per waypoint, `<north> <east> <z> [name]`, in metres from the
  start point. Names may contain spaces; a waypoint without a name gets none.
- `##END` closes the plan.

## Decisions

D1. **Waypoint axes: first north, then east.** Checked against seven real
routes with a plan: with north/east read in that order the recorded track
passes within 1 to 20 m of most waypoints (one route within 4 m and 1 m);
read the other way round it misses them by up to 440 m. The plan shares the
recording's frame (`NNN.DAT` X north, Y east, design spec of #5591).
*Alternative:* east first. Rejected by the data.

D2. **The third waypoint value is kept but not shown.** It was 0 in every plan
seen; it may be a depth. It is parsed and kept on the waypoint, and nothing is
drawn from it. *Alternative:* draw it as depth in 3D. Rejected: no evidence of
its meaning.

D3. **The plan is read from the stored bundle when the page opens, not stored
twice.** The bundle already holds the `.T` byte for byte. A provider reads the
route's source file, decodes the bundle and parses the `.T`; routes imported
before this change show their plan at once, with no migration. The settings
already stored as `sourceMetadata` stay as they are (sync and old builds keep
reading them). *Alternative:* store the plan in a new column. Rejected: a
schema change for data that is already kept.

D4. **The plan is drawn from its own start point (`$`).** Waypoints are
offsets from `$`, so they are placed with `offsetToGeoPoint($, north, east)`
and do not follow the route's anchor, correction, rotation or scale: the plan
is what the diver planned, the route is what the console recorded. The anchor
logic is untouched. A plan without a `$` point (or with an invalid one) is
listed on the card but not drawn. *Alternative:* draw it relative to the
route's anchor. Rejected: the route's samples are rebased on the active start,
so the anchor is not the plan's origin.

D5. **Show and hide the plan on the route map with a map control, not in the
layers menu.** The layers menu holds synced per-diver chart settings; a plan
toggle there would need a new setting and a schema change for a per-route
view. A round control under the map's corner controls switches the planned
course on and off for this page (on by default), only when the route has a
plan to draw. *Alternative:* a synced setting in the layers menu. Rejected as
too heavy for this.

D6. **3D is out of this change.** The route's "3D view" plots time along the
floor, not position, so a plan does not belong there. The geographic seascape
is composed by the shared site scene pipeline; drawing a plan in it needs its
own design (draped line, label placement, the site view's other paths). Left
for a follow-up issue. *Alternative:* add a plan layer to the seascape now.
Rejected: it would double the change's size and risk.

D7. **The selected target (`SEL n`).** `n >= 1` names waypoint `n` of the
plan (1-based), highlighted on the card and the map. `0`, a missing value or a
number past the last waypoint selects none. A waypoint's number is its place
among the plan's waypoint lines, counting a line the parser cannot read or
drops (past the 100 km bound), so the card, the map and `SEL` keep the
console's numbering; `SEL` naming a dropped waypoint selects none.
*Alternative:* 0-based. Rejected:
in the real data `SEL 1` is set on plans with a single waypoint.

D8. **Settings are formatted where the format is known, else shown raw.**
`CALIB` (age, quality %, field strength µT), `DECL`, `DEV` and `INST.ANGLE`
(degrees) and `LOG` (`EXT, n pp100m` as an external sensor with n pulses per
100 m; `ConstSpeed, n mpm` as a constant speed, converted to the diver's
speed unit) are parsed; anything that does not match is shown as written.
`MODE` and the calibration age are shown as written: their meaning and units
are unknown.

D9. **The map's framing stays on the route.** The camera fits the recorded
route as before. The plan is close to it in every real case seen; a plan far
off would pull a short route into a corner. *Alternative:* fit route and plan
together.

D10. **#5920: every update path passes the new source's name.** The import
review's update and the dive edit page's staged update pass the preview's
`sourceRef`, as "Update from file" does. `StagedRouteFileUpdate` carries it,
and the repository's `_bundleRefFor` (D25 of the earlier spec) goes. A CSV
route updated with a ZIP is named after the ZIP, a ZIP route updated over
Bluetooth after the download (`NNN.DAT`). Routes already stored keep their
name until their next update. Route matching keeps working: it compares
`enc:NNN` keys, taken from the name or, for a bundle kept under a name
without its route number, from the bundle (D15).

D11. **A bundle without a `.T` shows no card.** CSV routes and bundles without
settings have neither card nor plan layer. A `.T` with settings but no plan
shows the settings without a plan section.

D12. **The settings sit in the Seacraft ENC card, under the battery.** They
describe the same console as the battery line, so they share its card rather
than adding one: a divider, a "Console settings" sub-heading, the rows and the
plan. A route without a `.T` shows the card as before. *Alternative:* a card
of its own. Rejected after review: one more card for the same device.

D13. **The route map sits right under the route's figures.** It is the
route's main view and comes before the dive, site and device cards.
*Alternative:* keep it last, under the correction card.

D14. **The plan's start point is read as before.** The first plausible `$`
line anywhere after `PLAN:`, also past `##END`, since it is the route's
fallback anchor and the anchor logic must not change.

D15. **A bundle keeps the name it was picked under; matching reads the
route from the bundle.** A ZIP saved as `reef-trip.zip` is kept under that
name, on import and on every update path, instead of the `NNN.zip` the
earlier spec's D6 gave it. Name and matching key come apart: a file read
for import keys by the route its console files hold (`navTrackFileKey`), and
a stored Seacraft ENC route whose name carries no route number keys by the
route in its stored bundle (`navTrackStoredSourceKey`), read from the ZIP's
directory without inflating anything. Every other route keys by its name as
before, so only routes kept under such a name cost a read of their file.
The duplicate check, the console's list of routes already stored and
"Update from file"'s name check all compare these keys. A name that names
another route (`014.zip` holding `013.DAT`) still becomes `013.zip`: a stored
name with a number is matched by that number, and would match the wrong
route. *Alternative:* a synced `source_key` column filled by a migration.
Rejected: a schema change for a case that needs the diver to rename the ZIP
(this app exports `NNN.zip`).

## Stress test

- *A `.T` that is not Latin-1 or has CRLF:* the file is decoded as UTF-8,
  which is what the console writes, and as Latin-1 only when its bytes are
  not valid UTF-8 (#6035; before that it was always read as Latin-1). Lines
  split on CRLF and LF.
- *A waypoint line with extra spaces or a name with spaces:* the name is the
  rest of the line, trimmed.
- *A plan with `#3` but fewer or more waypoint lines:* the lines win; the
  count is ignored.
- *Hundreds of waypoints:* the card lists them in a scrollable list inside the
  card, capped in height; the map draws them all. A number that outgrows its
  map mark or the card's number column is scaled down, never wrapped.
- *A waypoint more than 100 km north or east of the start:* dropped as
  damage. A scooter dive covers a few kilometres, and an offset large enough
  would overflow the distance and the map's projection into NaN.
- *A `.T` with none of the known settings and no plan, or a plan of its start
  point alone:* no empty heading; the card shows only what there is.
- *Long names:* the card's rows wrap; map labels are ellipsized.
- *A bundle that cannot be read:* the provider returns null; the page shows no
  card, never an error (the route itself was readable when imported).
- *The source file is a CSV:* no bundle, no card.
- *Units:* only the constant speed and the waypoint distances are unit-bound;
  both follow the diver's settings.
- *Web:* nothing native; the source file is read from the database.

## Testing

- Parser: upload time, plan name, waypoints (north/east/z/name), names with
  spaces, missing names, no plan, no `$`, invalid `$`, count mismatch, CRLF.
- Formatting helpers for `CALIB`, degrees, `LOG`.
- Provider: bundle with `.T`, bundle without, CSV source, unreadable source.
- Widgets: the card with settings and plan, highlighted target, no plan, unit
  conversion; the map control shows and hides the plan layer.
- #5920: the review update and the staged update store the new source's name;
  the repository keeps the name when none is given.
