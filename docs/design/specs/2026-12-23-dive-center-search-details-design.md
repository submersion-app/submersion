# Dive center "Search for details": design

Issue: #4663. Release: v1.8.9. Size: one search service, one sheet, one parser
for opening hours. No schema change. The opening hours part needs #4667, which
adds the field it fills.

## Intent

A diver adding a dive center knows its name and little else. Today they type
the address, phone and website by hand. They should be able to type the name,
search, pick the right place and have the rest filled in.

**Goals**

- Fill the address, coordinates, phone, email, website and opening hours from
  one search.
- Never lose anything the diver typed.
- Help with centers OpenStreetMap does not tag as dive centers. In a test of
  15 well-known names, 14 were found, and 5 of those only under another tag
  (a hotel, a bar, a resort, a tourist attraction, a sports shop).

**Not in this change**

- Images. None of the results in that test carried a photo or logo tag.
- User-supplied AI keys. The MCP server already covers that request.
- Searching the bundled catalogue from the form, or any change to the Import
  page that uses it.
- Refreshing many centers at once, or searching while the diver types.
  Nominatim's usage policy forbids autocomplete.
- The opening hours field itself: its column, editor, display, sync and export
  come from #4667.

**What would make it a failure**

- A typed value silently replaced.
- A diver told "nothing found" when the search in fact failed.

## Approaches

Where the details come from:

| Approach | Trade-off |
| --- | --- |
| **Live OpenStreetMap search (picked)** | Current data with street, postcode and hours; needs a connection |
| Bundled catalogue | Works offline; no street, postcode or hours, and only centers in the February 2026 snapshot |
| Google Places or similar | Richest data; needs a key, costs money and restricts storing results |

How matches appear:

| Approach | Trade-off |
| --- | --- |
| **A sheet, then fill the empty fields (picked)** | Fewest steps; the unsaved form is the review |
| Inline list under the name | No sheet; pushes the form down |
| A sheet, then a review step | Can replace typed values; adds a step every time |

Where opening hours go: **a field of their own (picked)**, over a line in Notes
or leaving them out. The mockup showed that field as free text. It is instead
the structured, per-day field #4667 is building, the same one dive sites have,
so centers do not end up with two kinds of opening hours.

The maintainer picked the rows marked above. Everything below is a proposal by
the author of this document.

## The button

"Search for details" sits directly under the Name field in the header card's
editor, so it is on a new center and on an existing one. It is disabled while
the name is blank.

## The sheet

```
 Search for details
 [ Pro Dive Cairns                    ] (search)

 Dive businesses
 Pro Dive Cairns
 Shields Street, Cairns City, Cairns, Australia
 Phone, website, opening hours

 Pro Dive Cairns
 Parramatta Park, Cairns, Australia
 Website

 Other places
 ...
 (c) OpenStreetMap contributors
```

- It opens with the search already running. The box holds the name, followed
  by the city and country when they are filled in, separated by commas.
- The diver can edit the box and search again with the button or Enter.
  Typing alone never searches.
- If the first search included a city or country and finds nothing, it is
  repeated once with the name alone, and the box then shows the name alone.
- Each row shows the place's name, its address, and which contact details it
  has. Two groups, "Dive businesses" first, then "Other places"; a heading
  shows only when its group has rows.
- States: searching, results, "No matches" with advice to add a town or
  shorten the name, and "Couldn't reach OpenStreetMap" with Try again. A
  refusal by the service, a timeout (10 seconds) and an unreadable answer all
  count as the last one, never as no matches.
- The credit line links to openstreetmap.org/copyright.
- The sheet follows the existing centre sheets (`showPriceEditSheet`):
  scroll-controlled, safe area, drag handle. Its list scrolls, so 20 results
  fit a phone, and long names and addresses wrap.

## Picking a match

The sheet closes and the match fills every **empty** field in the sitting:
street, city, state or province, postal code, country, coordinates, phone,
email, website and opening hours.

- The name stays as the diver typed it.
- Coordinates are one value: both are filled or neither.
- One exception to "empty": coordinates that came from looking up a typed
  address in this same sitting are replaced, whether the form did it by itself
  or the diver used the Map card's "Look up from address". They may be only a
  town's center, and the match is exact. Coordinates the diver typed, picked
  on the map, took from their own location or had already saved are kept.
- A half-typed pair of coordinates counts as filled, so it is not
  overwritten. Today only the Map card's own text holds it, so the card tells
  the sitting while its text is not a readable pair.
- Nothing is saved until the diver saves the center.
- A message says how many details were filled, with Undo. Undo puts back each
  field the match filled, except any the diver has changed since. When there
  was nothing to fill, the message says so and has no Undo.

## The search

A new service beside the other geocoding code, separate from
`LocationService.forwardGeocode`, which asks for one result and no contact
details.

- Request: Nominatim `/search` with `format=jsonv2`, `addressdetails=1`,
  `extratags=1`, `limit=20`, in the diver's place name language
  (`placeNameLanguageProvider`).
- It waits its turn on the shared `LocationService.throttle`, so every
  Nominatim request in the app still keeps to one per second.
- Its address, like that of every other Nominatim request in the app, can be
  changed or switched off without an update: see
  [Place Lookup Service](../../developer/place-lookup-service.md). Added after
  review, since Nominatim's usage policy requires it.
- It sends the app's existing user agent and nothing about the diver. Only
  the text in the box is sent, and only on a search.
- It must work in the web app too, so it uses `package:http` rather than
  `dart:io`. A browser sends its own user agent.
- The result type keeps "no matches" and "failed" apart.

**Which results show.** Kept: results whose category is amenity, shop, club,
office, tourism, leisure, craft or building. The rest (roads, reefs, towns) is
dropped, and so is anything tagged as a dive site (`scuba_diving:divespot`,
`scuba_diving:depth`, `scuba_diving:maxdepth` or `scuba_diving:entry`).

A dive business is `amenity=dive_centre`, `shop=scuba_diving` or
`club=scuba_diving`, or an amenity, shop, club, office or craft that also has
a `sport` tag including `scuba_diving` or any other `scuba_diving:*` tag. The
`sport` tag alone is not enough: OpenStreetMap also uses it for dive sites.
Everything else that is kept goes under "Other places". Within each group,
Nominatim's order is kept.

**How values are read**

| Field | From |
| --- | --- |
| Street | road, with the house number where the country writes it: after the road by default, before it for the US, Canada, the UK, Ireland, Australia, New Zealand and France |
| City | city, else town, else village, else municipality |
| State or province | state, else province, else region, through the existing `normalizeGeocodedRegion` |
| Postal code, country | postcode, country |
| Phone | phone, else contact:phone, else contact:mobile |
| Email | email, else contact:email; dropped when the form would refuse it |
| Website | website, else contact:website, else url |
| Opening hours | opening_hours, read as described below |

Where a tag lists several values separated by semicolons, phone, email and
website take the first one.

## Opening hours

OpenStreetMap writes hours as text, such as `Mo-Fr 10:00-18:00; Sa
10:00-13:00`. A small parser turns that into the app's `OpeningHours` value.
Of 897 real values on dive businesses, 90% describe a plain week, some with a
holiday rule added.

- Read into a week: days, day ranges and day lists, one or more time ranges a
  day, `off` and `closed`, times with no day (every day), and `24/7`. Rules
  separated by semicolons replace earlier ones for the same day; rules
  separated by commas add to them. A day not mentioned is closed.
- Public and school holiday rules (`PH`, `SH`) have no place in the week. The
  week is still read, and the original text goes in the hours' note.
  Beside `24/7` only the note is filled: "Open 24/7" would be wrong on a
  holiday the text says is closed.
- Anything else (seasons, sunrise, "by appointment", hours past midnight,
  overlapping times) is not guessed at: the original text goes in the note and
  no week is filled.
- The hours are filled only when the center has none, as one value.

**Order of work.** Everything except opening hours is independent of #4667 and
is built first. The hours part is added last, on top of `main` once #4667 has
merged. If #4667 is still open when the rest is ready, the maintainer decides
whether to wait or to ship without hours and add them after.

## Constraints

- Every new string is translated in all supported languages.
- Styling comes from `docs/developer/ui-conventions.md`.
- Pull request #6014 (center stamps) and #4667 change some of the same files.
  This change adds no column, so the overlap is small.

## Testing

Tests come first, with no real network in any of them.

- Reading an answer: each field's source and fallbacks, semicolon lists,
  house number order, a missing address, dropped categories and grouping.
- The service: none found versus refused, timed out, offline or unreadable;
  the name-only retry; the throttle is used.
- Filling: empty versus typed fields, coordinates from the automatic lookup
  versus the diver's own, half-typed coordinates, Undo with and without later
  changes, nothing to fill.
- The sheet and button: every state, disabled on a blank name, 20 long
  results at phone width.
- The hours parser: each form above, holiday rules, every kind it must not
  guess at, and samples of real values.

## Left to the builder

File layout, class names, exact wording and icons, and how the form marks
coordinates that came from an address.
