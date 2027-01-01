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
| OpenStreetMap `salt` tag | salt or fresh, for the lake or river found | the natural-layer request the location lookup already makes, with `extratags=1` |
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

The result is certain only when the water holds the position.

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
- **The bulk fill skips uncertain results.** No one sees them one by one. Of
  the 312 fresh-water sites with a position in the built-in catalogue, the
  sea table places 15 in a sea, 10 when site types are considered.
- **OpenStreetMap answers with the nearest feature when none holds the
  point**, so a result counts as certain only when the feature's bounding box
  holds it.
- **A site that misses only its water type is asked about its water alone.**
  Every marine site is then answered offline; otherwise the first run after
  the update would send an address request for each of them.
- **Existing water types are never replaced**, by a refresh either.

## Not included

Exact salinity, new datasets, and a suggestion on the merge page.
