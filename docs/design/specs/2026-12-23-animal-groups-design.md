# Animal groups: log "a turtle" without naming the species

Issue: #5692. Release: v1.8.9.

## Intent

A diver often cannot tell which species they saw, or only has a guide's vague
name ("Spanish Lobster"). Today every sighting must name one catalogue entry,
and all 685 built-in entries are exact species, so the diver either records
something they are not sure of or records nothing. The workaround, a custom
species called "Turtle", counts as one more species on the life list.

This feature lets a diver log a **group** ("Turtle", "Lobster", "Nudibranch"):
honest about what they know, still on the dive, and changeable to the exact
species later.

## Goals

- A built-in list of common groups, translated like the rest of the catalogue.
- A switch that marks a diver's own entry as a group.
- Groups never inflate a species count.
- Naming the species later uses the change-species flow that exists (#5893).

## Non-goals

- No lists of which species belong to a group (approach B below).
- No taxonomy ranks. The issue deliberately avoids genus and family.
- No filtering of species by location, which the issue mentions as a possible
  separate request.
- No automatic conversion of custom species a diver already made. Their
  "Turtle" stays a species until they turn its switch on.

## Anti-goals

- Two screens disagreeing about how many species a diver has seen.
- An import losing a scientific name because a group had the same common name.
- Two devices disagreeing about whether an entry is a group.

## Approaches

- **A. A flag on the catalogue entry (chosen).** A group is an ordinary
  `species` row marked as a group. Sightings, photo tags, a site's expected
  species, search, sync and the maps already work on those rows. The work is in
  the places that count species.
- **B. The flag plus a list of member species per built-in group.** "Which
  nudibranch was it?" would open on about 30 nudibranchs. It costs lists that
  must be written and kept up as the catalogue grows, and a diver's own groups
  would have none. A diver who comes back to fix a sighting usually knows the
  name by then. B can be added later without redoing A.
- **C. A separate table for groups.** Ruled out: every sighting, photo tag and
  site list requires a species row, so each of them would need a second,
  optional reference, and older versions of the app could not read them.

## Decided with the maintainer

- Groups come from both a built-in list and a switch on custom entries.
- Approach A.

The rest of this document is the design proposed for approval.

## Behaviour

### One rule for counting

**Anything that counts or ranks species leaves groups out. Anything that lists
what was seen on a dive or at a site shows them, after the species.**

| Leaves groups out | Shows groups |
| --- | --- |
| Species page total, new this year, growth chart, newest additions | The dive's marine life list and its profile markers |
| Species page category chips' numbers | The Species page's own Groups section |
| Insights: species spotted, most common sightings, best sites by variety, the new species observation, species seen on the site map | A trip day's list of what was seen |
| Home: species total, new species, species seen lately, an outing's species count | A site's marine life section, expected species and the dive editor's suggestions from that site |
| Species map: the number on a site's pin | Species map: the side list, a site's card and the map of one chosen group |
| Insights map, sightings layer: a site's species count | Insights map, sightings layer: the diamonds (a group is a sighting), a site's card and the species picker |
| Connections: its species and their search | Dive search and filters by species |

Where one line sums up a list that shows both, it says both: **3 species, 1
group**, or **1 group** when there are only groups. That covers the dive's
marine life heading, the dive editor's summary, a trip day's line and the "this
dive carries" line in the data quality dialogs. The plain numbers beside
"Spotted here" and "Expected species" count the entries under them, groups
included.

A site where only groups were logged keeps its pin on the species map, as a
plain marker without a number, so its groups stay reachable.

### Species page

- Groups the diver has logged sit in a **Groups** section after the species
  list, with the note that they are not counted as species. The section is
  absent when no group has been logged.
- Search, the category chips' selection, the sort and the without-photo filter
  apply to both. Group by (first seen, trip, site) applies to species only; the
  Groups section stays last.
- A diver who has logged only groups sees that section, not the empty state.
- A group's card carries a **Group** badge in place of the rarity badge (New,
  Seen once, Mastered).

### Picker

- A group shows a **Group** badge where a species shows its scientific name.
- Within each category, groups come before species, so "turtle" lists Turtle
  first.
- "Add <name>" opens the online lookup, as today. Beside **Create without
  lookup** there is a new **Create as a group**, so "Spanish Lobster" can be
  added as a group on the spot. It appears only where create without lookup
  creates an entry.
- The same picker serves photo tags and changing a sighting's species, so both
  accept groups.
- The multi-select picker for a site's expected species shows the badge too.

### A group's own page and editor

- The page shows the hero, description, where, when and how deep it was seen,
  the sightings and photos. It shows no scientific name or class.
- Custom entries get a **This is a group, not a species** switch. Built-in
  entries do not: a built-in species stays a species and a built-in group stays
  a group.
- While the switch is on, the scientific name, class and online lookup are
  hidden. Saving a group stores neither name nor class. This matters beyond
  tidiness: a custom entry whose scientific name matches the catalogue is folded
  into that species. Turning the switch off again before saving brings the
  typed values back.
- Turning the switch on or off moves the entry's past sightings into or out of
  the counts at once. Nothing on the dives changes.

### ID practice and photo identification

- Practice never asks about a group or offers one as an answer, even when
  photos are tagged with it.
- Photo identification suggests species only. It matches on scientific names,
  which groups do not have, so it needs a test rather than new behaviour.

### Imports, exports and names that clash

A diver may have their own "Turtle" species beside the built-in Turtle group.

- An imported sighting **with** a scientific name never matches a group.
- With only a common name, a built-in species of that name wins, then the
  diver's own entry, then a built-in group. So "Turtle" from another app
  attaches to the diver's own Turtle if they have one, else to the group.
- The UDDF export carries the flag as one of the app's own fields. A file that
  says an entry is a group matches or creates a group; one that says it is not
  never matches a group. Only a file that says nothing uses the order above.
- **Create as a group** reuses a group of that name, and otherwise makes one
  even when a species has the same name.
- The agent access species document reads and writes the flag, for custom
  entries only, under the same rule as the editor.

### Sync

- The flag travels with custom entries, and with a built-in group the diver has
  edited, as edited built-in species do. An untouched built-in group does not
  travel; each device adds it from its own catalogue.
- **The compatibility floor rises to this rung**, so a device on an older
  version stops taking changes from updated devices until it is updated too.
  Without that, the older device would drop the flag, keep counting the group
  as a species even after updating, and could later send "not a group" back to
  every device. The floor was raised for the same reason when sightings gained
  a time (v402).
- An entry sent by an older version carries no flag. It reads as a species when
  it is new here and keeps this device's flag when it is not.

## The built-in groups (40)

Common English names, checked against the catalogue so none repeats an existing
species' name.

- **Fish (15):** Angelfish, Barracuda, Butterflyfish, Clownfish, Frogfish,
  Goby, Grouper, Lionfish, Moray Eel, Parrotfish, Pufferfish, Scorpionfish,
  Seahorse, Triggerfish, Wrasse
- **Shark (1):** Shark
- **Ray (3):** Ray, Stingray, Manta Ray
- **Turtle (1):** Turtle
- **Mammal (3):** Dolphin, Whale, Seal or Sea Lion
- **Invertebrate (12):** Anemone, Crab, Cuttlefish, Jellyfish, Lobster,
  Nudibranch, Octopus, Sea Cucumber, Sea Star, Sea Urchin, Shrimp, Squid
- **Coral (2):** Hard Coral, Soft Coral
- **Plant (2):** Kelp, Seagrass
- **Other (1):** Sea Snake

Each has a name and a one-sentence description in all 12 app languages.

## Constraints

- One new column on `species`, not null, default false. No existing row is
  rewritten, and no existing catalogue entry becomes a group. It needs a schema
  rung (540: main is at 533, and open pull requests that it has passed
  will take the numbers before it).
- The catalogue asset goes to version 6, which re-applies it on every device.
  Built-in group ids keep the `sp_` prefix the name lookup relies on.
- Text comes from the app's translations; colours, type and spacing from the UI
  conventions.
- `insights_repository.dart`, `species_repository.dart` and
  `sync_data_serializer.dart` are already large; keep additions small.
- Works for 5 dives and 15,000: the exclusion belongs in the SQL, not in a pass
  over every sighting.

## Left to the builder

- The badge's exact widget, reusing an existing chip or badge style.
- Whether the Groups section reuses the Species page's grouped sections.
- The names of the column, ids and translation keys.
