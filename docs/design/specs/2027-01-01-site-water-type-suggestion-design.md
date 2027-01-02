# Suggesting a site's water type from its position

Issue: #6387

## Goal

A dive site with coordinates and no water type is offered one. The value is
worked out once, taken by the diver, and stored on the site; a dive without
its own water type already reads it from there.

## Sources

| Source | Answers | Request |
|---|---|---|
| Bundled IHO sea table | the sea a position lies in, or within 4 km of | none |
| OpenStreetMap `salt` tag | salt or fresh, for the lake or river found | the natural-layer request the location lookup already makes, with `extratags=1`; a second one for the outline where that decides |
| Site types | lake, quarry, river | none |

`WaterEvidence` holds what the position says. `suggestWaterType` combines it
with the site types and says whether the result is certain.

## Rules, first match wins

1. Cenote, spring or pool: nothing.
2. A feature tagged `salt=yes` or `salt=no`: that.
3. Lake or quarry: fresh, never certain. River: the same, but nothing when a
   sea is in reach, since it may be an estuary.
4. A sea: brackish for the Baltic and its gulfs, the Black Sea and the Sea
   of Azov; nothing for the Kattegat, the Sea of Marmara and the Rio de la
   Plata; salt for the rest.

A tagged feature is certain when its outline holds the position. A sea is
certain when the table's outline holds the position and OpenStreetMap has no
lake or river there. A feature that is only near a quarry is not its water.

`salt=yes` only says "not fresh", and brackish lagoons carry it too, so it
speaks over a sea only where that sea is salt. `salt=no` always does.

## Where it is used

- **Editor:** a button under the water type. It sets nothing until tapped.
  Opening a site asks the sea table only, so it never makes a request. Look
  up from coordinates, and a position taken from the device or the map, also
  check what the table said against OpenStreetMap while the water type is
  empty. The place names do not wait for that.
- **Fill in missing location details:** writes a certain result to an empty
  water type. An uncertain one is left for the editor.
- **Refresh place names** does not touch the water type. Its confirmation
  lists place names only, and dives without a water type of their own take
  the site's.

## Decisions

- **A missing `salt` tag is not fresh water.** The Grevelingenmeer, a salt
  lake, has none.
- **The sea table is asked before OpenStreetMap**, as the body of water
  already is. The other order would add a request per marine site to every
  lookup, also where nobody uses the water, such as a tap on the map picker.
  The check is a separate step (`confirmWater`) for the editor and the fill.
- **The check covers every answer of the table**: a sea that is only within
  4 km, and the listed inland waters. A tagged lake that holds the position
  then speaks for the water type. The body of water keeps the sea's name.
- **The sea table alone is never certain.** Its outlines take in Lake Ladoga,
  the St. Lawrence, the IJsselmeer and more: 10 of the 312 fresh-water sites
  with a position in the built-in catalogue lie inside one. The known cases
  are listed and suggest nothing. The bulk fill, which no one checks site by
  site, writes only what the check confirmed.
  A lake or river in the answer blocks that, unless its outline shows that
  it does not hold the position.
- **OpenStreetMap answers with the nearest feature when none holds the
  point**, so the feature's outline is checked. Its bounding box is not
  enough: a long lake's box covers much land and other water.
- **An outline rules a lake out only well away from it.** It comes simplified
  by up to 0.001 degrees (about 100 m), which cut a quarter off a small quarry
  lake on Gotland, and a dive is often recorded on the shore. Within twice
  that distance, or on an island in the lake, the water type stays open.
- **The outline is a request of its own**, made only for a lake, a river or a
  feature tagged fresh. Nominatim cannot simplify Lake Huron's within 20
  seconds, which would cost every lookup there its answer. It sends that one
  in full in two, so a simplified outline that takes too long is asked for
  in full.
- **A site that misses only its water type is asked about its water alone.**
  The first run after the update would otherwise send an address request for
  every site that is already complete.
- **Existing water types are never replaced.**
- **A lookup note keeps the site types** an empty water type was judged with.
  A pool stays empty whatever the sea says, and must be offered again once
  the diver corrects its type.

## Not included

Exact salinity, new datasets, and a suggestion on the merge page.
