# Dive center "Search for details" Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** From a dive center's name, find it on OpenStreetMap and fill the empty fields of the unsaved form.

**Architecture:** A pure reader turns Nominatim's answer into `OsmPlace` values; a small service fetches it over `package:http` on the app-wide throttle. A sheet shows the matches and pops with the picked one, and a pure function writes it onto the page's `EditSession`, returning an Undo. Nothing here touches the database.

**Tech Stack:** Flutter, Riverpod, `package:http`, `url_launcher`, existing `EditSession` and `OpeningHours`.

**Spec:** [2026-12-23-dive-center-search-details-design.md](../specs/2026-12-23-dive-center-search-details-design.md)

## Global Constraints

- One Nominatim request per second app-wide: every request awaits `LocationService.throttle`.
- Search only on opening the sheet, the search button, Enter or Try again; never while typing.
- Timeout 10 seconds. Refused, timed out, offline and unreadable all read as failed, never as "No matches".
- `package:http` through `createPlatformHttpClient`, so the web app works. User agent: `Submersion Dive Log App`.
- Only empty fields are filled. The name is never changed.
- Every new string goes in all 12 ARB files; run `flutter gen-l10n`. No em-dashes, no emojis, no colour or spacing literals.
- A `SnackBar` with an action sets `persist: false`.
- No database, sync or export change.
- Run only the test files named in each task, by path.

## Review Focus

- An older search answering after a newer one: only the newest shows (Task 3).
- The sheet closed while a search runs: no error, nothing filled (Task 3).
- One malformed entry in an otherwise good answer: it is skipped, the rest show (Task 1).
- A tag that is blank or only separators (`" ; "`): treated as absent, not filled as blank (Task 1).
- Names with `&`, `#` or non-Latin letters: encoded, so the whole name is searched (Task 2).

---

### Task 1: Read places from an OpenStreetMap answer

**Files:**
- Create: `lib/features/dive_centers/domain/entities/osm_place.dart`
- Create: `lib/features/dive_centers/data/services/osm_place_reader.dart`
- Test: `test/features/dive_centers/data/services/osm_place_reader_test.dart`

**Interfaces:**
- Produces: `class OsmPlace extends Equatable` with `String name`, `bool isDiveBusiness`, nullable `String` `street`, `city`, `stateProvince`, `postalCode`, `country`, `phone`, `email`, `website`, `openingHours` (raw text), nullable `double` `latitude`, `longitude`, and `String get addressLine` (street, city, state, country, blanks left out, joined with `, `).
- Produces: `List<OsmPlace> readOsmPlaces(List<Object?> json)`, dive businesses first, Nominatim's order kept within each group.

- [ ] **Step 1: Write the failing tests.** Use a `_hit({category, type, name, address, extratags})` map builder. Names and assertions:
  - `reads every field`: Pro Dive Cairns, `address: {house_number: 116, road: Spence Street, city: Cairns City, state: Queensland, postcode: 4870, country: Australia, country_code: au}` gives street `116 Spence Street`, the other fields as given, latitude and longitude parsed from strings.
  - `the house number follows the road except where the country writes it first`: `de` gives `Leibnizstraße 12`; each of `us ca gb ie au nz fr` gives `12 Main Road`.
  - `city falls back to town, village, then municipality`.
  - `the state drops one that restates the country` (`Metropolitan France` with province `Var` gives `Var`).
  - `contact tags back up the plain ones`: `contact:phone`, then `contact:mobile`; `contact:email`; `contact:website`, then `url`.
  - `a list of phones, emails or websites keeps the first`; `opening hours keep the whole text`.
  - `a blank tag is no value`: `" ; "` gives null phone.
  - `roads, reefs and towns are dropped`: categories `highway`, `natural`, `place`.
  - `a tagged dive site is dropped`: `tourism=attraction` with `scuba_diving:maxdepth`.
  - `what counts as a dive business`: table of the three tags, `shop=sports` with `sport: swimming;scuba_diving`, `office=company` with `scuba_diving:courses` true; `tourism=hotel` with `sport: scuba_diving` and `amenity=bar` with no tags false.
  - `dive businesses come first, each group in the order given`.
  - `an entry that is not a place is skipped, the rest are read`: `[3, null, {}, <good hit>]` gives one place.
  - `a place with no name of its own uses the first part of its display name`.
- [ ] **Step 2: Run** `flutter test test/features/dive_centers/data/services/osm_place_reader_test.dart`. Expected: FAIL, `osm_place_reader.dart` not found.
- [ ] **Step 3: Implement** both files. Kept categories, dive tags and site tags are the spec's lists, as named constants. Use `normalizeGeocodedRegion` from `location_service.dart`; drop its `@visibleForTesting`.
- [ ] **Step 4: Run the same test.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-centers): read dive centers from an OpenStreetMap search`.

### Task 2: The search service

**Files:**
- Create: `lib/features/dive_centers/data/services/osm_place_search_service.dart`
- Create: `lib/features/dive_centers/presentation/providers/osm_place_search_providers.dart`
- Test: `test/features/dive_centers/data/services/osm_place_search_service_test.dart`

**Interfaces:**
- Consumes: `readOsmPlaces`, `OsmPlace`.
- Produces: `sealed class OsmPlaceSearch`; `OsmPlacesFound({required String query, required List<OsmPlace> places})`; `OsmPlaceSearchFailed()`.
- Produces: `OsmPlaceSearchService({required http.Client client, NominatimThrottle? throttle, Duration timeout = const Duration(seconds: 10)})` with `Future<OsmPlaceSearch> search(String query, {String? fallbackQuery, required String languageCode})`. A null throttle reads `LocationService.throttle` at each request.
- Produces: `osmPlaceSearchServiceProvider`, which closes its client on dispose.

- [ ] **Step 1: Write the failing tests** with `MockClient` and a zero-gap throttle:
  - `asks Nominatim for twenty places with contact tags`: host `nominatim.openstreetmap.org`, path `/search`, parameters exactly `q, format=jsonv2, addressdetails=1, extratags=1, limit=20, accept-language=de`; header `User-Agent: Submersion Dive Log App`.
  - `a name with & and # and non-Latin letters is searched whole`: `Sun & Sea #1 伊豆` round-trips through `request.url.queryParameters['q']`.
  - `nothing found is found with no places`; `a 429 is a failure`; `an unreadable body is a failure`; `an answer that is not a list is a failure`; `a ClientException is a failure`; `no answer in ten seconds is a failure` (fake async).
  - `finding nothing asks again with the fallback`: two requests, result `query` is the fallback; `a failure does not ask again`; `a fallback equal to the query is not asked`.
  - `every request waits for the throttle`: a counting throttle sees 2 waits across a search and its fallback.
- [ ] **Step 2: Run** the test file. Expected: FAIL, service not found.
- [ ] **Step 3: Implement.** Decode `response.bodyBytes` as UTF-8. "Finds nothing" means no places left after `readOsmPlaces`. The timeout covers each request, not the wait for the throttle.
- [ ] **Step 4: Run the same test.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-centers): search OpenStreetMap for a dive center by name`.

### Task 3: The sheet

**Files:**
- Create: `lib/features/dive_centers/presentation/widgets/dive_center_search_sheet.dart`
- Modify: the 12 `lib/l10n/arb/app_*.arb`, beside the `diveCenters_import_*` keys
- Test: `test/features/dive_centers/presentation/widgets/dive_center_search_sheet_test.dart`

**Interfaces:**
- Consumes: `osmPlaceSearchServiceProvider`, `OsmPlaceSearch`, `placeNameLanguageProvider`.
- Produces: `Future<OsmPlace?> showDiveCenterSearchSheet(BuildContext context, {required String name, String? city, String? country})`.
- Produces: keys `dive-center-search-field`, `dive-center-search-submit`, `dive-center-search-retry`.

English copy (prefix `diveCenters_search_`): `title` "Search for details"; `field` "Name and town"; `submit` "Search"; `searching` "Searching OpenStreetMap"; `diveBusinesses` "Dive businesses"; `otherPlaces` "Other places"; `noMatches` "No matches"; `noMatchesHint` "Add a town, or try a shorter name."; `failed` "Couldn't reach OpenStreetMap"; `tryAgain` "Try again"; `openingHours` "Opening hours"; `filled` "{count, plural, =1{1 detail filled in} other{{count} details filled in}}"; `nothingToFill` "Nothing new to fill in".

- [ ] **Step 1: Write the failing widget tests** with a fake service holding a `Completer` per call:
  - `opens searching for the name, city and country`: query `Pro Dive, Cairns, Australia`, fallback `Pro Dive`; with no city or country, query `Pro Dive`, fallback null.
  - `shows each match under its heading`, and `a heading with no rows is not shown`.
  - `a row lists the contact details it has`: `Phone, Website, Opening hours`.
  - `after a fallback the box shows the name alone`.
  - `typing does not search; Enter and the button do`; `a blank box does not search`.
  - `no matches says so`; `a failure says so and Try again repeats the search`.
  - `only the newest search shows`: complete the second, then the first.
  - `closing while searching is quiet`: pop, complete, `tester.takeException()` is null.
  - `picking a match returns it`; `the credit opens the copyright page`.
  - `twenty long results fit a phone`: 360 by 640, text scale 1.3, no overflow, last row reachable by scrolling.
- [ ] **Step 2: Run** the test file. Expected: FAIL, sheet not found.
- [ ] **Step 3: Add the strings to every ARB** and run `flutter gen-l10n`. Arabic plurals need two, few and many.
- [ ] **Step 4: Implement the sheet**, following `showPriceEditSheet`. The credit is `© OpenStreetMap contributors`, untranslated as in `MapTileConfig`, linking to `https://www.openstreetmap.org/copyright`. A sequence number discards older answers.
- [ ] **Step 5: Run** the test file and `flutter test test/l10n/<the guard files that scan new strings>` by path. Expected: PASS.
- [ ] **Step 6: Commit** `feat(dive-centers): a sheet of OpenStreetMap matches`.

### Task 4: Fill the form, with Undo

**Files:**
- Create: `lib/features/dive_centers/presentation/editing/dive_center_autofill.dart`
- Modify: `lib/features/dive_centers/presentation/editing/dive_center_header_card_editor.dart` (`_onAddressFocus`, the button under Name)
- Modify: `lib/features/dive_centers/presentation/editing/dive_center_map_card_editor.dart` (`_onTyped`, `_writeStored`, `dispose`, `_lookUpAddress`)
- Modify: `docs/user/buddies-and-dive-centers.md`
- Test: `test/features/dive_centers/presentation/editing/dive_center_autofill_test.dart`, and the existing header and map card editor tests

**Interfaces:**
- Consumes: `OsmPlace`, `showDiveCenterSearchSheet`.
- Produces: `DiveCenterFill fillDiveCenterFrom(EditSession<DiveCenter> session, OsmPlace place)`; `class DiveCenterFill { final int count; void undo(); }`.
- Produces: `void rememberAddressCoordinates(EditSession<DiveCenter>, DiveCenterCoordinates)` and `void rememberHalfTypedCoordinates(EditSession<DiveCenter>, bool)`, kept as session notes. Coordinates are replaceable while the sitting's value equals the remembered one.

- [ ] **Step 1: Write the failing tests** on a bare `EditSession`:
  - `fills every empty field and counts them`: 9 for a full place, coordinates counting once.
  - `keeps what the diver typed`; `keeps the name`; `keeps stored values`; `a blank value counts as empty`.
  - `an email the form would refuse is left out`; `half a position fills no coordinates`.
  - `coordinates from an address lookup are replaced`; `picked, typed or stored ones are kept`; `ones picked after a lookup are kept`; `half-typed ones are kept`.
  - `Undo puts back what it filled`, looked-up coordinates included; `Undo keeps a field changed since`; `nothing to fill counts none`.
  - Header editor: `the button is off while the name is blank`; `a picked match fills the text fields and says how many`; `the message's Undo empties them`; `a match with nothing new says so with no Undo`.
  - Header editor: `an automatic lookup's coordinates give way to a match`.
  - Map editor: `a half-typed latitude survives a match`; `clearing it makes the coordinates empty again`.
- [ ] **Step 2: Run** the three test files. Expected: the new tests FAIL.
- [ ] **Step 3: Implement.** Undo records each field's `fieldRevisionOf` after the fill and puts back the previous value only where it is unchanged. Read the messenger before opening the sheet, and fill only if the session is neither disposed nor frozen. The button's key is `dive-center-edit-search`.
- [ ] **Step 4: Run** the three test files. Expected: PASS.
- [ ] **Step 5: Describe the search** in the user guide's dive center section: what it fills, that it needs a connection, and that the text searched is sent to OpenStreetMap.
- [ ] **Step 6: Commit** `feat(dive-centers): fill a dive center's details from OpenStreetMap`.

### Task 5: Read OpenStreetMap opening hours

**Files:**
- Create: `lib/core/opening_hours/osm_opening_hours.dart`
- Test: `test/core/opening_hours/osm_opening_hours_test.dart`

**Interfaces:**
- Produces: `OpeningHours? openingHoursFromOsm(String? text)`; null only for blank text.

- [ ] **Step 1: Write the failing tests**, each with exact days and minutes:
  - `08:00-17:00` is every day; `Mo-Fr 10:00-18:00; Sa 10:00-13:00`; `Mo,Th off; Tu,We,Fr 15:00-18:00`; `Mo-Fr 10:00-12:30,15:00-20:00`; `Mo 12:00-16:00;Tu, We 12:00-18:00`; `Sa-Mo 09:00-12:00` wraps; `24/7` is always open; `Mo-Su 00:00-24:00` ends at 1440.
  - `a later rule replaces the day`: `Mo-Su 09:00-17:00; We off`.
  - `a comma adds a rule`: `Mo-Fr 11:00-19:00, Sa 10:00-18:00` and `Tu-Sa 09:00-10:00, Tu-Sa 14:00-16:00`.
  - `holiday rules keep the week and the text`: `Mo-Fr 10:00-19:00; PH off` and `Sa, Su, PH off` give the week, with the whole text as the note.
  - `what it cannot read is a note alone`, a table: `Apr-Oct 09:00-18:00`, `sunrise-sunset`, `"by appointment"`, `Mo-Fr 15:00+`, `Mo-Su 10:00-08:00`, `07:00-12:00,02:30-08:00; Su 04:00-08:00`, `Mo-Su 09:00-17:00; Tu[2] closed`, `Mo-Fr 25:00-26:00`, `Tu-Su; Mo off`.
  - `blank is none`.
- [ ] **Step 2: Run** the test file. Expected: FAIL, file not found.
- [ ] **Step 3: Implement** a small tokenizer (day, time range, `off`/`closed`, `PH`/`SH`, `,`, `;`); any other token, or overlapping ranges in a day, gives the note alone.
- [ ] **Step 4: Run the same test.** Expected: PASS. Then check the parser against the 897 values collected in the scratchpad: no exception, and about 90% read as a week. Record the figure in the PR; do not commit the data.
- [ ] **Step 5: Commit** `feat(opening-hours): read OpenStreetMap opening hours`.

### Task 6: Fill opening hours (needs #4667 on main)

**Files:**
- Modify: `dive_center_autofill.dart`, its test, and the user guide paragraph

**Interfaces:**
- Consumes: `openingHoursFromOsm`, and from #4667 `diveCenterOpeningHoursField` (`EditField<DiveCenter, OpeningHours?>`).

- [ ] **Step 1: Merge `origin/main`** once #4667 is there; regenerate code; `flutter analyze`. If it has not merged, ask the maintainer whether to wait or ship without this task. When shipping without it, take "Opening hours" out of the sheet's rows, since picking the match would not fill them.
- [ ] **Step 2: Write the failing tests:** `hours are filled when the center has none` (count 10 for a full place); `hours the center has are kept`; `text that cannot be read is filled as a note`; `Undo empties them`.
- [ ] **Step 3: Implement**, then **run** the autofill test. Expected: PASS.
- [ ] **Step 4: Commit** `feat(dive-centers): fill opening hours from OpenStreetMap`.

### Task 7: Screenshots and final checks

- [ ] **Step 1: Before any code (run ahead of Task 1):** capture the add form at phone and desktop width.
- [ ] **Step 2: After Task 6:** the same two, plus the sheet with results in light and dark, with no matches, and the filled form with its Undo message. Render them from a throwaway widget test with real fonts, not a running build, and do not commit it.
- [ ] **Step 3:** `dart format .`, `flutter analyze`, and every test file this plan names. Expected: no issues, all pass.
