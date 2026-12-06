# Sort hoses by length (issue #2149)

## Intent

A diver with dozens of hoses (the requester owns about 50) wants the
Equipment page to put them in length order, so the 22" LP hose is found by
position rather than by reading every name.

## Goals

- A **Hose Length** option in the Equipment page's sort sheet.
- While it is the active sort, each hose row shows its length, so the order
  is readable at a glance.

## Non-goals

- Sorting by any other numeric attribute (lift, weight, ports).
- The gear sort on a dive (`EquipmentItemSortField`): its pickers leave spare
  hoses out, so the option would not help there.
- A hose length column in table mode.

## Approaches

1. **Dedicated `EquipmentSortField.hoseLength`** (chosen): one enum value,
   sorted in memory from the curated `hose_length_m` attribute that list
   reads already hydrate. No schema, sync or query change.
2. Generic "sort by attribute": a field picker plus per-type rules. Far more
   than the issue asks for.
3. Also adding it to the dive gear arrangement: no benefit, as above.

## Design

- **Sort sheet:** `EquipmentSortField.hoseLength` after Service Due, with a
  straighten icon and a localized "Hose Length" label (Title Case, like the
  other sort options). Saved per diver like
  the other sorts; a build without the value decodes it as unknown and falls
  back to the starting sort (Name).
- **Order:** ascending is shortest first; the direction arrow reverses it.
  An item with no hose length (every non-hose, and hoses with no length set)
  sorts after every item with one in both directions, as undated gear does
  for the date sorts. Equal lengths and the no-length tail fall through to
  the existing name-then-id tie-break. Grouped by type, other groups are
  therefore A to Z; in a flat list the hoses come first by length, then the
  rest A to Z.
- **Rows (chosen in design review):** only while this sort is active, a hose
  with a length shows it in place of the type word ("Hose"), as
  `formatAttributeValue` renders it: the diver's short-length unit (cm or
  in), or the item's own entry unit when one is set (issue #4534).
  Detailed and compact tiles use the trailing column's first line; the dense
  tile uses its 80 px type column. A hose without a length keeps "Hose".
- **Table mode:** follows the same comparator; no new column. Picking a field
  or direction in the table's sort sheet clears any column-header sort, which
  would otherwise keep the table in its own order (found in review).

## Left to the builder

- How the active sort reaches the tiles (a parameter from the list is
  preferred over each tile watching the sort provider).
- Test layout, following the existing comparator and tile tests.
