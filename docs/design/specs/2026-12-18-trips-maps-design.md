# Maps on the Trips list, and a map and timeline on the planned trip page

Release: v1.8.9

## Intent

The Trips list and the page of a trip that has not started are plain to look
at: grey cards with one icon each, and a text header over one summary card.
The maintainer's words: "not attractive enough to look at. It needs some
color or something like a map."

A trip is about a place. Both pages should show that place, so they are
worth looking at and the diver can see at a glance where each trip is.

## Goals

- The Trips list opens on a world map with a pin for each trip.
- Each detailed trip card shows a small map of that trip's own sites.
- A planned trip's Overview opens on a map of where the diver is going.
- A planned trip with dates gets the day timeline a started trip has: the
  strip of days fixed at the top, the whole trip or one day under it.
- The planned Overview gains colour: a countdown pill and tinted row icons.
- Every map follows the diver's chosen map style and the tile cache.

## Non-goals

- The Overview of a trip in progress or in the past (the story view) is
  not changed. It already has its timeline and a map for each day.
- Table mode. It stays a spreadsheet: no world map, no card maps.
- Card maps on compact and dense rows. They keep their current leading icon.
- A setting to hide the maps.
- Geocoding the trip's free-text `location`. A trip is pinned only from
  coordinates it already has.
- Changes to the schema, to sync, or to any stored data.

## Anti-goals

- A map that catches the list's or the page's scroll. Every embedded map is
  locked; pan and zoom happen on a full screen page.
- A blank or broken-looking state. A trip with nothing to pin must look
  intentional, on both pages.
- One query per trip. A diver with several hundred trips must get every
  trip's points from one read.
- A list that builds a map for rows that are off screen.

## Where a trip's points come from

A trip has no coordinates of its own. Its points are derived from three
sources, each only where coordinates are present:

1. The sites of the trip's dives: the active diver's dives the trip's Dives
   tab lists (`getDiveIdsForTrip`), logged and planned, with drafts left out
   (`is_draft = 0`). This is wider than the scope `TripCountryQueries` uses
   for flags (`DiveStatsScope`), which a planned dive is outside of.
2. The sites on the trip's wish list (`trip_site_wishes`), ticked off or not.
3. The trip's itinerary days that carry a latitude and longitude (a port or
   anchorage). A trip with no dates shows no itinerary days anywhere
   (`tripStoryItinerary`), so it is pinned from dives and wishes only.

Rules:

- One point per site per trip, however many dives and wishes name it.
- A larger trip counts its valid side trips' points as well as its own, the
  way its dive figures already count their dives (`tripDivesJoinSql` in
  `lib/features/trips/data/side_trip_sql.dart`). A side trip counts only its
  own.
- Only trips the current diver profile can see are read, with the same
  visibility filter the trip list and `TripCountryQueries` use. Wishes and
  itinerary days carry no diver id, so a side trip's are counted only when
  the side trip itself is visible to the profile, as `topLevelTripFilter`
  treats parents (issue #3933).
- A trip with no points has no entry.

A trip's **anchor** is the single place it is pinned on the world map: the
centre of its points on the sphere (the normalised mean of their unit
vectors), so a trip that straddles the date line is pinned in the Pacific
and not in the Atlantic. One point is its own anchor.

## The Trips list

### World map

A world map is the first row of the list in detailed, compact and dense
modes, on phone and on desktop. On desktop it sits in the list pane, above
the trips, and stays there whatever the right pane shows.

- It scrolls away with the list. It is not pinned.
- It shows the trips the list shows: the active filter and search apply.
- It is absent when no listed trip has a point, and in table mode.
- The camera fits every anchor with padding, with a cap on how far it zooms
  in, so a diver with one trip sees a region and not a street.
- It is locked: a drag over it scrolls the list, and a trackpad scroll passes
  through to the list (`LockedMapInteraction`, `LockedMapScrollPassthrough`,
  as the story's day cards do). Pins stay tappable.
- A button in its corner opens the same map full screen, where it pans and
  zooms and carries the map layers control, as the day map's full screen
  page does.

Pins:

- A trip that has ended: a dot in the scheme's primary colour.
- A trip that has not ended, or has no dates: a dot in the scheme's tertiary
  colour that carries the trip's type glyph (the sailing icon for a
  liveaboard, the take-off icon otherwise). Colour is never the only
  difference.
- The selected or highlighted trip: its dot drawn larger with a second
  border, so it is found without relying on colour.
- Trips whose pins would overlap at the current zoom share one badge with
  their count, grouped with `groupNearbyPins`
  (`story/day_map_pin_groups.dart`). Tapping the badge opens a bottom sheet
  that lists those trips by name and dates, newest first, built lazily;
  choosing one acts as tapping its pin. A sheet and not a popup menu,
  because the map is locked and a diver who dives one home region can have
  one badge holding several hundred trips.
- Each pin and badge is its own semantics node, a button, labelled with the
  trip's name (or the count of trips), as the day map's pins are.

Tapping a pin does exactly what tapping that trip's row does, through the
same handler: on a phone it opens the trip, in the desktop list pane it
selects the trip and opens it on the right, and in selection mode it ticks
the trip. On the full screen map, tapping a pin opens the trip.

### Card maps

In detailed mode, a trip card's leading slot shows a small map in place of
the round icon when the trip has at least one point.

- It is a rounded square the size of the leading slot, not interactive and
  excluded from semantics: the card's own label already describes the trip.
- The camera fits the trip's points, with a low zoom cap so trips to one
  region share tiles and a single site shows its coastline, the reasoning
  `gps_track_thumbnail.dart` gives for its own cap.
- It draws the basemap alone (`MapOverlayScope.none`) and a small dot per
  point, tertiary for a trip that has not ended and primary otherwise.
- While tiles load, or with none cached and no network, it shows the map's
  background with its dots. It never shows a spinner.
- The card keeps the round icon when the trip has no points, when the card
  shows a cover photo behind it, and while the row is in selection mode
  (where the slot holds the checkbox, as now).
- The list stays a builder list; a card map is built only for a row on
  screen, inside a `RepaintBoundary`.

## The planned trip page

This is the Overview of a trip before its first day, or with no dates.
Today it is `TripPrepareOverview`, one scrolling page, chosen in
`trip_overview_tab.dart` when the trip `startsAfter(clock.now())` or has no
dates.

### Day timeline

A planned trip with dates takes the started trip's layout: the day picker
strip (`TripDayPicker`) fixed at the top, with one scrolling page under it
that is either the whole trip or the day picked in the strip. This is the
layout of `TripStoryView`, and it is built by reusing that view, not by
copying the strip into the prepare page:

- The strip is the story's strip as it is: a leading Trip tile, then one tile
  per day of the trip. A planned dive is drawn as the strip already draws an
  undived plan (`tripUndivedPlanIdsProvider`); a day with nothing planned is
  an empty tile and still opens its day.
- The Trip tile shows the **planned whole-trip page**: the map banner, the
  header with its countdown pill, the summary card, the vessel, the notes
  and the documents. That is today's prepare page with the banner on top.
- A day tile shows the story's existing day page (`TripStoryDayPage`) for
  that day: its own map, its plan (itinerary notes, the day's part of the
  trip's notes, its planned dives) and the diver's history at its port or
  site (`trip_story_day_plan.dart`). These already handle a day that has not
  come yet, because a trip in progress has days ahead.
- A planned trip opens on the Trip tile, as an ended trip does. The trip
  page keeps the selection across tabs, as it does for a started trip.
- The strip folds while an editor is open on the whole-trip page, as it does
  for a started trip (`tripStoryTripPageCards`), so a phone keyboard leaves
  the editor room. The summary card's Plan row joins the cards that fold it.
- On the trip's first day, the page becomes the started trip's page. The
  strip, its days and the selection carry over; only the whole-trip page
  changes, from the planned one to the story's.

A trip with no dates has no days, so it has no strip: its Overview is the
planned whole-trip page alone. So is the page of a trip being created
(`trip_detail_page_creating.dart`, `tabRows: false`), which has nothing
stored to draw days from.

### Map banner

A map banner is the first thing on the planned whole-trip page, edge to
edge, above the header and directly under the strip.

- Its points are the trip's points as defined above. Site points are dots in
  the tertiary colour; an itinerary stop is the flag the day map already
  uses for a port.
- When two or more itinerary stops have coordinates, a dashed line joins
  them in order of their date, drawn through `MapTrackStyle` so it reads on
  light and dark tiles. The date and not the stored day number, which goes
  stale when a trip's start moves (issue #2664) and collides between a
  larger trip and its side trips.
- Pins that would overlap are drawn as one badge with their count.
- It is locked, like the story's day cards, and the whole banner is one
  button: a tap anywhere on it, pins included, opens it full screen. Its
  pins are not buttons of their own, and its one semantics node says how
  many sites and stops the map shows.
- Full screen, it pans and zooms and carries the map layers control.
  Tapping a pin there shows that site's or port's name; tapping a badge
  lists its sites and ports by name, and choosing one shows it.
- It shows the trip as stored. On a page unlocked for editing, a site added
  to the wish list appears on the banner at Save, as the rest of the
  Overview's layout does.
- It is taller on a wide page than on a phone, and never taller than about a
  third of the space under the strip, so the header and summary stay on the
  first screen.
- A day's page under the strip keeps its own day map. The banner is the whole
  trip's map and shows only on the Trip tile, so the two never stack.

With no points, the banner's place holds a short invitation instead: one
line saying that the sites the diver wants to dive will show on a map here,
and a button that opens the Dives tab, where the wish list lives. The
invitation is left out on the page of a trip being created (`tabRows:
false`), which has no tabs and nothing stored.

### Colour

- The countdown under the dates ("In 74 days") becomes a pill:
  `tertiaryContainer` fill, `onTertiaryContainer` text, with a small
  calendar icon. This is the upcoming branch of `TripStoryHero`, which only
  a planned trip reaches.
- Each row icon of the summary card takes a feature accent, through
  `resolveFeatureAccent` on the list surface: Checklist takes `planning`,
  Gear takes `equipment`, Itinerary takes `trips` and Plan takes `settings`.
  These colours show for every diver, whether or not they have list accents
  on (the maintainer's call after seeing that setting is off by default);
  they come from the theme's palette, so they follow light, dark and each
  preset. The rows and their text do not change.

## Data and structure

- A domain entity for one point: trip id, latitude, longitude, kind (dive
  site, wished site, itinerary stop), site id where there is one, a label
  (site name or port name), and the day's date for a stop.
- A queries class beside `TripCountryQueries` that returns every visible
  trip's points in one read, keyed by trip id.
- A provider beside `tripCountriesProvider`, auto-disposed, invalidated by
  the same trip, dive and site changes, and also by wish list and itinerary
  changes.
- The anchor, the camera fit for a card map, and the route order are pure
  functions with unit tests, including a date line case.
- New widgets live under `lib/features/trips/presentation/widgets/`, one per
  file. `trip_list_content.dart` is already over the 800-line limit: the
  world map row and the card map are built in their own files and the list
  file only gains the calls. The trip list tile is not moved in this change.
- New strings go through the repo's l10n process for every locale.

## Approaches

**Where points come from.** One read for all trips, as the country flags
do. No alternative was considered viable: a read per trip costs hundreds of
queries on a long list.

**How the card maps are drawn.** Three ways were considered.

- Real map tiles in a small locked map per card. Looks like the two larger
  maps, follows the diver's map style, and is a pattern the Tracks list
  already ships. Costs tile downloads on first view, held down by a zoom cap
  and the tile cache.
- A drawn coastline from a bundled world outline. Instant and offline, but
  needs a new asset and painter, looks like an icon more than a map, and
  does not match the other two maps.
- A saved image per trip. Fast to scroll, but needs its own cache thrown
  away on every site, style or theme change.

Chosen by the maintainer: real map tiles.

**The planned page's days.** Two ways were considered.

- Reuse the story view, with a planned whole-trip page in place of the
  story's Trip page. One strip, one selection state, and the day pages the
  story already has for days ahead.
- Build a strip into the prepare page. Duplicates the strip's model,
  selection and folding, and the two would drift.

Chosen: reuse the story view.

**Layout decisions made by the maintainer, from mockups.**

- Trips list: both the world map above the list and a map on every card
  (over either alone).
- Planned trip page: the map banner on top (over a coloured header with a
  map card, and over a map card alone).
- Desktop: the world map in the list pane, as on the phone (over a large map
  in the summary pane).
- Planned trip page: add the day timeline (over leaving the days to the
  Itinerary tab), knowing that a trip with no planned dives shows empty day
  tiles.
- Timeline placement: fixed at the top, as on a started trip (over a strip
  under the banner and header, which scrolled with them).

## Calls made by the author

These were stated to the maintainer and not objected to, or follow from the
approved mockups. They are open to correction.

- Table mode has no maps; compact and dense rows have no card map.
- The world map follows the list's filter and scrolls away with the list.
- A pin tap is a row tap.
- Upcoming is the tertiary colour plus a glyph; selected is size.
- The pill and row icons take their colours from existing roles; no new
  colour role is added.
- A larger trip counts its side trips' points.
- The banner reads stored data and updates at Save.
- A cover photo keeps the card as it is today, with no card map. The card
  already drops its cover while it is selected, so a selected card shows
  its map there.
- A group of trips opens a bottom sheet, and the banner is one button.
- The four summary row accents: planning, equipment, trips, settings.

## Left to the builder

- Exact sizes, zoom caps and paddings, within the rules in
  `docs/developer/ui-conventions.md`.
- Whether the day map's private pin dot is extracted for reuse or a sibling
  is written.
- How the full screen pages are routed, following
  `trip_day_map_page.dart`.
- How the story view is opened up to take a planned whole-trip page (a
  parameter, a builder, or a small wrapper), and how the profile requests it
  makes for dives behave when a trip has only planned dives.
- The mechanism that shows a pin's name on the full screen banner map.

## Checks

Both pages are checked with few and many items and at phone and desktop
width: a diver with one trip and one with several hundred, a trip with one
site and a liveaboard with thirty, a trip with no points, long trip names,
and a trip across the date line. The planned page is also checked with no
dates, with dates and no planned dives, with a two-day trip and a
three-week one, and on the day it starts.
