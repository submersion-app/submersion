# Filter by altitude (#5783)

## Intent

Divers who dive mountain lakes want to find those dives and sites, and to
tag them automatically. The request: filter dives and dive sites by
altitude in the dive list, the site list and in rules, so a rule can add a
dive type such as "Mountain lake" to every dive at 800 m and over (the usual
threshold for a mountain lake).

## Today

- Altitude is stored on both rows: `dives.altitude` (the dive's own value)
  and `dive_sites.altitude`. A dive without its own reads its site's
  (`Dive.effectiveAltitude`).
- Rule conditions, the advanced filter in both lists, and the dive table's
  column-header filters all compile through the query registry
  (`QueryEntity` / `QueryField`). Neither the dive nor the site entity has an
  altitude field, so altitude cannot be filtered anywhere and the dive table
  lists the Altitude column in `kUnfilterableDiveColumns`. Rules can set
  altitude as an action but cannot test it.
- The query language's units (`QueryUnit.m` / `ft`) belong to the depth
  dimension only. Altitude has its own unit setting (`AltitudeUnit`), which a
  diver may set differently from depth.

## Goals

- `altitude` is a query field on dives and on sites: usable in rule
  conditions, the advanced filter text and the query builder.
- The dive list's Refine panel and the site filter sheet offer a min/max
  altitude range, with an active-filter chip.
- The dive table's Altitude column header offers a range filter.
- Numbers typed or shown for altitude follow the diver's altitude unit.

## Non-goals

- Altitude groups (Sea level, Group 1 to 3, Extreme) as filter choices. Their
  borders (300, 900, 1800, 2700 m) cannot express the 800 m case that
  prompted the request.
- Any change to how altitude is stored, derived or synced.

## Approaches

1. **Query field only.** Rules, advanced filter text and the table column
   get altitude; the filter panels do not. Smallest, but the issue asks for
   it in the lists, and typing a query is not discoverable.
2. **Query field plus range fields in both filter panels (chosen).** The
   query field carries rules and advanced filters; the panels get the same
   min/max fields depth has, lowered to that field. Matches the request in
   every place it names.
3. **Altitude-group chips in the panels.** Rejected: the groups do not break
   at 800 m.

## Design

- **Dive field.** `altitude` on `diveQueryEntity`, type number, a new
  `FieldDimension.altitude`. Its SQL is the effective altitude:
  `COALESCE({r}.altitude, (SELECT altitude FROM dive_sites WHERE id =
  {r}.site_id))`, the SQL twin of `Dive.effectiveAltitude`, so a filter
  matches the dive's Altitude column. Empty when both are null.
- **Site field.** `altitude` on `siteQueryEntity`, same dimension, on
  `{r}.altitude`.
- **Altitude dimension.** `UnitPrefs` gains the diver's `AltitudeUnit`;
  `unitForDimension` and the value conversion map the altitude dimension to
  it. `m` and `ft` typed after an altitude number are accepted and read as
  altitude units (they are no longer depth-only).
- **Filter state.** `DiveFilterState` and `SiteFilterState` gain
  `minAltitude` / `maxAltitude` (metres, inclusive), with copyWith, equality,
  lowering to `altitude >= x` / `altitude <= y` in `toQuery`, and whatever
  round-trips the other range axes (saved filters, column filter edits,
  chips).
- **Dive Refine panel.** An Altitude range row in the Conditions group,
  below Depth, typed in the diver's altitude unit and stored in metres,
  written only when its field changes (as depth is).
- **Site filter sheet.** An Altitude section below Depth, same behaviour.
- **Dive table.** `DiveField.altitude` leaves `kUnfilterableDiveColumns` and
  gets a number column filter on `altitude`.
- **No altitude.** A dive or site with no altitude anywhere matches no range
  bound (SQL comparison with NULL), and matches `altitude:none`.

## Left to the builder

- Labels and l10n keys, following the depth range's wording.
- Exact placement of chips and the range row's keys.
- Any other surface that enumerates filter axes (axis guards, active filter
  counts) picks up the new axis as the depth axis does.
