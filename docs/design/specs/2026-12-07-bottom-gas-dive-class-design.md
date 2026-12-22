# A dive's gas class from its bottom gas

Follow-up to #5495 (PR #5496).

## Why

A diver tagged their Nitrox dives with a logbook rule built from the #5496
recipe, `tanks[role in [backGas, sidemountLeft, sidemountRight] and o2 > 21]`,
and got 468 dives. Insights shows 508 Nitrox dives. The 40 extra are dives
with air bottom gas and a nitrox stage: Insights counts a dive under every mix
any breathing cylinder holds. The diver asked what a Nitrox dive is, and asked
for Insights and a rule to return the same dives.

The app has five definitions of "Nitrox dive" today:

| Where | Cylinders read | Nitrox when |
| --- | --- | --- |
| Insights Gas mix chart, its drill-down, Home Gas mix panel | any breathing cylinder, one count per mix | O2 > 21.5 |
| Insights Focus gas factor | the richest breathing cylinder | O2 > 21.5 |
| Query words `air`, `nitrox`, `trimix` | any breathing cylinder | O2 > 22 |
| Refine sheet's Gas chips | any cylinder, as an O2 range | O2 >= 22 |
| Excel export's summary counts | the first breathing cylinder | O2 > 22 |

In common usage the bottom gas names the dive: an air dive carrying EAN50 for
deco is an air dive with nitrox deco, and a 21/35 dive with EAN50 and oxygen
is a trimix dive.

## Decisions (Eric, 2026-12-07)

1. **Bottom gas.** A dive's gas class comes from its bottom-gas cylinders.
   One class per dive.
2. **One definition.** One SQL helper, with a Dart twin, drives every place
   above.
3. **A query field.** The dive gains a `gas` field (Air, Nitrox, Trimix) in the
   query language, so the rule builder offers it and a rule reads
   `gas = nitrox`.
4. **Threshold.** Nitrox is O2 above 22 with no helium, as `GasMix.isNitrox`
   names cylinders on the dive page: an analysed 22% fill is Air everywhere.
5. **CCR.** The diluent is a CCR dive's bottom gas; the oxygen supply and
   bailout cylinders are not.
6. **Release.** v1.8.8.

## The definition

Bottom-gas roles: every role except `stage`, `deco`, `bailout`, `pony`,
`oxygenSupply` and `suitInflation`. That is `backGas`, `twinSet`,
`sidemountLeft`, `sidemountRight`, `hydrotank` and `diluent`. A NULL, empty or
unknown role (a newer app's) is back gas, as `TankRole.fromName` and the
`tanks.role` field read it. Defining the set by exclusion is what makes an
unknown role count as bottom gas.

On a CCR dive (`dive_mode = 'ccr'`) each cylinder's role is the one
`ccrCylinderRole` gives, as the CCR gas schedule already reads it: an untagged
(back gas) cylinder is the oxygen supply when it holds 99% O2 or more and the
diluent otherwise, and a Twin Set is open-circuit bailout (#3374). So on a CCR
dive only the diluent is bottom gas (my call, from decision 5 and the existing
CCR reading: without it an air-diluent dive with an untagged O2 cylinder would
come out Nitrox).

A dive's gas class:

1. Take its bottom-gas cylinders. If it has none (only stages, say, or a CCR
   dive logged without its diluent), take its other breathing cylinders
   except an oxygen supply: an O2 supply never names a dive (my call).
2. Trimix if any of them has helium above 0; else Nitrox if any has O2 above
   22; else Air.
3. A dive with none of these has no gas class (NULL): `gas:none` finds it and
   the Gas mix chart leaves it out, as it leaves out a dive with no cylinders
   today.

"Any of them" ranks Trimix over Nitrox over Air, so a sidemount pair logged as
air and EAN32 is Nitrox. A mix below 20% O2 with no helium is Air, as the
Insights chart reads it today (my call: the class has three values, and such a
mix is almost always a mistyped air fill).

## Where it applies

- **SQL helper** `diveGasClassSql(dive)` in
  `lib/features/dive_log/data/sql/`, returning `'air'`, `'nitrox'`, `'trimix'`
  or NULL for the `dives` row aliased `dive`. Built from `TankRole` values so a
  new role lands on the right side without editing SQL.
- **Dart twin** `DiveGasClass` (`air`, `nitrox`, `trimix`) with
  `DiveGasClass.of(tanks, diveMode: ...)`, and `TankRole.isBottomGas`. A test pins
  the SQL and the Dart twin to the same answers on the same cylinders.
- **Query language:** a `gas` enum field on dives (`query_dives_gas`, "Gas",
  in all 12 locales), values labelled with the existing
  `insights_focus_gas_air`, `_nitrox`, `_trimix` strings. The words `air`,
  `nitrox` and `trimix` expand to the same SQL, so the bare word `nitrox` and
  `gas = nitrox` find the same dives. The `eanNN` words are unchanged: they
  name a mix, not a class.
- **Refine sheet:** the Gas chips (All, Air, Nitrox, Trimix) set a new
  `DiveFilterState.gasClass` that lowers to `gas = <class>`. It replaces
  `minO2Percent` and `maxO2Percent`, which only these chips set; the active
  filter chip shows the class name.
- **Insights:** the Gas mix chart, its drill-down, the Home Gas mix panel and
  its shift line, and the Focus gas factor all read the helper. The chart
  keeps its bars; each dive now counts once, so the Home panel's shares add up
  to 100%. The Gas mix info text (`DiveTerm.gasMixCounting`) changes from "a
  dive counts under each mix" to "each dive counts once, by its bottom gas",
  in all 12 locales, and so does its summary ("How many dives breathed each
  gas mix" becomes one about each dive's bottom gas); the code comments
  citing #3048's double counting change with it.
- **Explore:** a `gas` field (Explore query schema 8), so "my nitrox dives"
  names the class (follow-up, Eric's choice).
- **Dive list scrubber:** its gas ticks read the class (follow-up).
- **Excel export:** the summary's Air, Nitrox and Trimix counts use
  `DiveGasClass.of` for open-circuit dives; CCR and SCR dives keep their own
  rows as today (my call).

## Saved searches made with the old chips (Eric, 2026-12-07)

Saving flattens a query, so the shapes the old Gas chips produced are stored
exactly as the same conditions typed by hand. Eric chose to rewrite them
anyway, knowing an identical hand-typed condition is rewritten too:

| Old chip | Stored condition | Becomes |
| --- | --- | --- |
| Air | `tanks[o2 >= 20 and o2 <= 22]` | `gas = air` |
| Nitrox | `tanks[o2 >= 22]` | `gas = nitrox` |
| Trimix | `tanks[o2 <= 21]` | `gas = trimix` |

- **Where:** `saved_queries` rows whose subject is `dives` (saved searches and
  Insights saved groups). Rules and course requirements are built in the
  query editor, not from the chips, and are left alone (my call). A matching
  scoped group anywhere in the tree is replaced; the rest of the query is
  kept. The rewrite decodes with `queryNodeFromJson`, rewrites the tree and
  writes `queryNodeToJson` back only when it changed. Unreadable JSON is left
  alone.
- **A data rung** (v429) runs it once over the table, as an edit the next
  sync publishes: it moves `updated_at` and clears `hlc`, and
  `backfillMissingHlc` (which now lists `saved_queries`) stamps and sends
  the row, so a peer takes it by its clock.
- **Nothing rewrites a row as it arrives or as a revert puts it back.** A
  search saved after v429 may hold the same shape on purpose (typed, or
  Explore's O2 range), and every device must read it the same way. Eric
  chose this after the final review found that rewriting inbound rows made
  devices disagree for good.
- **Change log:** `saved_queries.query_json` joins
  `changeLogRewrittenColumns` with a repair gated on the logged version
  (`changeLogValuesRewrittenBefore`): a value logged before v429 comes back
  rewritten, as the rung left it, and a later one exactly as logged. Nothing
  is refused, so a search deleted before the update can still be restored.
- An older build that receives a rewritten query cannot read `gas` and shows
  it as invalid until it updates, as with any new field.

## What still differs, by design

Insights counts only dives in its statistics scope (`DiveStatsScope` with
`gas: true`): it leaves out dives excluded from statistics or from gas
statistics, planned dives, drafts and gauge-mode dives. A rule matches every
dive. So for a diver with such dives the rule can match more dives than the
chart shows. The chart's drill-down lists exactly the dives it counts. The
reply to the diver says so.

## Non-goals

- `GasMix.name`, gas colours, gas switch types and the download path's
  `isNitrox` are about one cylinder, not a dive, and stay as they are.
- The class is computed, never stored: the only migration is the saved
  search rewrite above.
- The Gas mix chart does not go back to a pie.

## Testing

- SQL helper against a real database: air back gas plus EAN50 deco is Air;
  21/35 plus EAN50 plus O2 is Trimix; an air-diluent CCR dive with an O2
  supply is Air; a sidemount pair air plus EAN32 is Nitrox; a 22% back gas is
  Air and 22.1% is Nitrox; a NULL and an unknown role count as back gas; a
  dive with only a stage cylinder falls back to it; a suit inflation bottle
  never counts; no cylinders gives NULL.
- The Dart twin gives the same class on the same fixtures.
- `gas = nitrox`, the word `nitrox` and the Refine Nitrox chip return the same
  dive ids, equal to `getGasMixDiveIds('Nitrox')` for dives in the stats
  scope.
- The Gas mix distribution counts each dive once.
- The saved search rewrite: each chip shape becomes its class, a shape nested
  in a larger query is replaced in place, an unrelated O2 condition
  (`tanks[o2 >= 30]`) is untouched, unreadable JSON is untouched, the rung
  clears `hlc` and moves `updated_at` on rewritten rows only, the backfill
  publishes them, and a row that arrives keeps the shape it was sent with.
