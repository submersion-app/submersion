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
| OpenStreetMap `salt` tag | salt or fresh, for the lake or river found | the natural-layer request the location lookup already makes, with `extratags=1` and the outline |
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

## Where it is used

- **Editor:** a button under the water type. It sets nothing until tapped.
  Opening a site asks the sea table only, so it never makes a request.
- **Fill in missing location details:** writes a certain result to an empty
  water type. An uncertain one is left for the editor.

## Decisions

- **A missing `salt` tag is not fresh water.** The Grevelingenmeer, a salt
  lake, has none.
- **The sea table is asked before OpenStreetMap**, as the body of water
  already is. The other order would add a request per marine site.
- **The sea table alone is never certain.** Its outlines take in Lake Ladoga,
  the St. Lawrence, the IJsselmeer and more: 10 of the 312 fresh-water sites
  with a position in the built-in catalogue lie inside one. The known cases
  are listed and suggest nothing. The bulk fill, which no one checks site by
  site, also confirms each sea with one request. The editor does not.
  A lake or river in the answer blocks that, unless its outline shows that
  it does not hold the position.
- **OpenStreetMap answers with the nearest feature when none holds the
  point**, so the feature's outline is checked. Its bounding box is not
  enough: a long lake's box covers much land and other water.
- **A site that misses only its water type is asked about its water alone.**
  The first run after the update would otherwise send an address request for
  every site that is already complete.
- **Existing water types are never replaced**, by a refresh either.

## Not included

Exact salinity, new datasets, and a suggestion on the merge page.
