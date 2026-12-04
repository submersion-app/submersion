# Site picker: "Nearby" from the trip's sites or GPS

Issue: #5191. Amends the area memory of
[2026-11-13-site-catalogue-picker-design.md](2026-11-13-site-catalogue-picker-design.md).

## Problem

For a dive with no GPS of its own, the site picker measured "Nearby" from the
site of a neighbouring dive: the nearest one of the same trip, else any one
within three days either side. Only when neither existed did it ask the device
for a fix.

The three-day rule assumes the dives of a few days cluster in one area. A diver
who dives a different lake every day, some of them 100 km apart, gets
yesterday's lake: the device is never asked, and when none of their sites lies
within 50 km of yesterday's site, "Nearby" is empty although the phone has a
fix.

## Decision

The anchor of a dive with no GPS of its own:

1. **The dive belongs to a trip**: the trip the dive is assigned to, else the
   trip whose dates cover the dive's calendar day (`findTripForDate`, the
   lookup a downloaded dive joins a trip by; when trips overlap, the one that
   started last). The anchor is that trip's logged sites, however long the
   trip and however far apart in time its dives are.
2. **No trip**: no inferred anchor. The picker asks the device for a fix, as it
   did before area memory. The three-day rule is gone.

A dive with its own GPS is unchanged: that point is the anchor.

### What a trip anchor holds

`SiteAreaAnchor` gains `siteIds`: every site of the trip's dives, located or
not. Its `point` and `placeLabel` stay those of the trip dive nearest in time
whose site has coordinates; `point` becomes nullable for a trip none of whose
sites has coordinates yet.

A side trip counts as part of its parent, as everywhere else trips are
counted (#3658, `side_trip_sql.dart`): the trip's dives are those of the
parent and its valid side trips, plus the dives assigned to no trip whose
calendar day falls within the parent's dates (a dive not yet filed into the
trip it was made on). Planned dives, the dives being edited and other
divers' dives are left out, as before. An unfiled dive whose day lies in two
overlapping trips counts for both.

A trip with no dive at a site yet (its first dive) gives no anchor, so the
device is asked. A trip whose sites all lack coordinates gives an anchor
with no `point`: its sites still lead "Nearby", and the device's fix stands
in for the point, for the 50 km circle and the built-in section.

### What the picker shows

With a trip anchor, "Nearby" lists the diver's sites that are either one of
the trip's sites or within 50 km of `point`, by name and without distances,
as the inferred area did before. Listing the trip's sites by id brings in a
road trip's earlier stops however far away they are, and a site without
coordinates that was dived on the trip. Keeping the 50 km circle still offers
a site near the latest stop that the trip has not used yet.

The built-in "More sites near ..." section stays measured from `point`, or
the device's fix when the trip has none.

The caption under the title says "This trip's sites and those near them"
instead of "Near the sites of your other dives".

## Stress test

- **Diving a different lake every day, no trip**: no anchor, the device's fix
  is used. This is the case the issue was opened for.
- **Logging a trip at home weeks later**: the dives are in the trip, so the
  trip's sites lead and the device (at home) is not asked. This is the case
  area memory was built for, and it still works, now without the three-day
  limit's help.
- **First dive of a trip**: no site logged yet, no anchor, device fix. At home
  weeks later that fix is wrong, but nothing better is known; searching still
  works, and the next dive of the trip is anchored.
- **Desktop, no trip**: no fix, no "Nearby" section, only the grouped list.
  This was already so for a dive with no neighbour.
- **Overlapping trips**: the assigned trip wins; unassigned, the one that
  started last, matching the trip a download files the dive into.
- **A trip with hundreds of dives**: one query over the trip's dives with
  sites, ordered by time distance; the picker filters its own already loaded
  site list by id. No per-site query.
- **Bulk edit**: `forDives` passes the earliest selected dive's time and trip
  to the same `forDive`, so it follows the same rule.
