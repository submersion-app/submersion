# Rebreather mount (issue #5785)

## Intent

A rebreather diver wants to say how the unit was worn on a dive (backmount,
sidemount or chestmount), and wants a sidemount rebreather dive to count as a
sidemount dive where the app counts dives by how their gas was carried.

The mount is already recordable: a Rebreather equipment item has a
`mount_configuration` attribute (`back`, `chest`, `sidemount`; catalog in
`equipment_attribute_catalog.dart`, issue #804), and the gear figure and trim
scene already draw a dive's rebreather on the back, chest or side from it
(`FigurePlacementTable.contributesSidemountRig`, `forType`). What is missing is
the counting: the tank configuration classifier (`classifyTankConfiguration`)
puts every CCR or SCR dive under Rebreather before it looks at sidemount, and it
never reads the dive's gear, so a sidemount rebreather dive is never counted as
sidemount anywhere.

## Goals

- A rebreather dive whose linked rebreather item is sidemount-mounted is counted
  under its own Configuration row, Sidemount rebreather, on the Insights Tank
  configuration card, with a matching Refine filter chip and `tankConfig` query
  value.
- The dive detail says how the rebreather was worn, from the linked item.

## Non-goals

- A per-dive mount column, or any schema change.
- A mount on dives with no rebreather item linked; such dives stay Rebreather.
- Splitting the Rebreather row by back and chest mount.
- Any change to open-circuit sidemount detection (tank roles).
- A query-language field for the mount itself (the `tankConfig` value covers the
  counting need).

## Anti-goals

- Two sources for one fact: the counting and the figure must read the same
  attribute with the same rule, so a dive is never counted as sidemount while
  drawn backmounted, or the other way round.
- Breaking the card's promise that Configuration shares add up to the whole.
- A filter chip whose matches differ from the card row it shares a label with.

## Decisions (Eric, 2026-12-19)

1. **Own row.** A sidemount rebreather dive gets a new base configuration,
   `TankBaseConfiguration.sidemountRebreather`, labelled "Sidemount rebreather".
   Every dive still has exactly one base, so Configuration shares still add up to
   100%.
2. **One chip per row.** The Refine filter's tank configuration chips gain a
   Sidemount rebreather chip, and every chip matches exactly the dives its card
   row counts. "All sidemount dives" is the Sidemount and Sidemount rebreather
   chips together (chips already combine as any-of). `tankConfig` matches the
   same way: `sidemount` is open-circuit sidemount only, `sidemountRebreather` is
   the new value, `rebreather` excludes it.
3. **"No mount" means not recorded.** An item with no `mount_configuration`
   value, or a dive with no rebreather item, is not sidemount.
4. **The mount comes from the dive's rebreather item.** No dives column. This
   reverses an earlier choice of a dives column, made before the existing
   equipment attribute came to light.

## Approaches considered

| Approach | Trade-off | Outcome |
| --- | --- | --- |
| Read the linked rebreather item's `mount_configuration` | One source of truth that the figure already reads; no schema, sync, UDDF or bulk edit work. A dive with no rebreather item linked cannot be counted; a unit rebuilt between mounts needs a second item. | Chosen |
| A dives column defaulted from the item, with fallback | Covers a rare per-dive override, but two sources need fallback rules and the figure would have to follow the dive. Most work. | Rejected |
| A dives column only | Spec'd first; disagrees with the figure whenever the item says otherwise. | Rejected |

## Design

### The rule

A dive is a **sidemount rebreather dive** when both hold:

- the classifier's existing rebreather test passes (mode CCR or SCR, or a
  Diluent or Oxygen supply cylinder); and
- any item the dive's gear figure draws (a root of `GearTree.build`: a
  top-level link, or an assembly part whose assembly is not on the dive) is of
  type `rebreather` with curated attribute `mount_configuration` =
  `sidemount`. A part of an assembly that is on the dive is drawn as that
  assembly and does not count; "installed in" is not read, as the dive figure
  does not read it (corrected after the final review: the first rule copied
  the equipment-set figure instead).

"Any" matches `contributesSidemountRig`, which the figure uses, so counting and
drawing agree. The rule lives in one Dart predicate shared by the classifier
path and the figure, or the figure's predicate is reused directly; it is not
written twice.

### Classifier

- `TankConfigurationDive` gains `hasSidemountRebreather` (bool, default false).
- In `_base`, the rebreather branch returns `sidemountRebreather` when that flag
  is set, `rebreather` otherwise. Nothing else in the classifier changes.
- The SQL functions `tank_config_base` and `tank_config_summary` take a seventh
  argument: an `EXISTS` over `dive_equipment` joined to `equipment`
  (`type = 'rebreather'`) and `equipment_attributes`
  (`attr_key = 'mount_configuration'`, `is_custom = 0`,
  `value_text = 'sidemount'`). The argument is built from the same key and value
  constants the Dart predicate uses.
- `kTankConfigurationTables` gains `dive_equipment`, `equipment` and
  `equipment_attributes`, so a query field over the tank configuration re-runs
  when gear links or the attribute change.
- The Insights tank configuration stats provider must refresh when a dive's gear
  or an item's attribute changes; follow how it learns of tank changes today.
- Every other caller that builds a `TankConfigurationDive` (Dart-side) passes the
  flag from the dive's gear where it has it, or false where the call site has no
  rebreather meaning (state each such site in the plan).

### Insights card and filters

- `tank_configuration_labels.dart` labels the new base; the card shows the row
  like any other (largest first, tapping opens exactly that row's dives).
- The card's info sheet gains a Sidemount rebreather term: counted when the
  dive's rebreather item is set to sidemount mount.
- The Refine group's ordered chip list adds Sidemount rebreather after
  Sidemount.
- `tankConfig` gains the value through the enum's names, with localized query
  words like the other values.
- Saved filters and queries that named `rebreather` keep working and now exclude
  sidemount rebreather dives; that is the decided meaning.

### Dive detail

- Under the Dive mode row, on a CCR or SCR dive with a linked rebreather item
  that has a `mount_configuration`, a read-only "Rebreather mount" row shows the
  attribute's existing localized choice label (Back mount, Chest mount,
  Sidemount). With several such items, the row lists the distinct values in
  gear order, joined with commas.

## Left to the builder

- Where the shared predicate lives (equipment domain vs a small core helper),
  keeping the figure and classifier on one definition.
- The info-sheet wording and the detail row's exact placement.

## Tests

- Classifier (Dart): sidemount rebreather on CCR, on SCR, and on an OC dive with
  a Diluent cylinder gives `sidemountRebreather`; back, chest, unset and no item
  give `rebreather`; a sidemount rebreather item on a plain OC dive with no
  rebreather cylinder leaves the classification as it was.
- SQL function parity with the Dart classifier: a dive with a linked
  sidemount-mounted item, one with a custom (non-curated) attribute row of the
  same key that must not count, one with the item linked as a part of an
  assembly on the dive that must not count, and an orphaned part that does.
- Query field and Refine chip each return exactly the card row's dives.
- Widget tests: the card row and label, the Refine chip, the dive detail row
  shown and hidden.
