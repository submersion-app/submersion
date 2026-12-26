# Dive site "From SSI" Implementation Plan

> Executed inline, task by task, test first. Steps use checkboxes.

**As built:** the button is left out of a browser by a device capability,
`DeviceCapabilities.ssiSiteFill` (false in the web table), as
`docs/developer/web.md` asks, and not by `HostPlatform.isWeb` or the
`offerSsiFill` argument Task 6 names. Each locale file gained 11 strings, not
the 12 Task 4 says. `PRIVACY.md` gained a section and no table row: that table
lists features that send a site's coordinates. The review after the PR added
a link with no scheme or with words around it, numbers with leading zeros
or in another script's digits, a limit on the place lookup, on the page's
size and on a name's length, and a page read in one pass; the spec has them.

**Goal:** A diver pastes an SSI dive site link or number on a site's Location card and the site's empty name, position, Website and place names are filled in.

**Architecture:** Two pure readers (the pasted text, and the page's JSON-LD), one fetch service over an injected `http.Client`, one fill function over the site's `EditSession`, one sheet and one button. It follows the dive center "Search for details" files (#4663) one for one. No schema change.

**Tech Stack:** Flutter, Riverpod (`package:submersion/core/providers/provider.dart`), `package:http`, `flutter_test` with `package:http/testing.dart`.

**Spec:** `docs/design/specs/2026-12-25-site-fill-from-ssi-design.md`

## Global Constraints

- The only address ever asked is `https://www.scubago.com/en/explore/divesite/<digits>`, built by the app. Redirects are followed by hand, at most 3, and only to `https` on `scubago.com` or `www.scubago.com`.
- One GET per press of Fill, with `User-Agent: LocationService.userAgent`, a 10 second timeout, nothing cached.
- A fill writes only empty fields, changes the sitting only, and can be undone.
- A read that failed is never told as "no such site".
- The log never holds the pasted text, the link, the number or the page.
- Not built on the web (`HostPlatform.isWeb`).
- Colours, type and spacing from `docs/developer/ui-conventions.md` (`Spacing.*`, theme text styles), never literals.
- Every new string is in `app_en.arb` and translated in the 11 other ARBs; `flutter gen-l10n` runs once, after all 12 are written.
- Tests run by file path only. Never a folder, never the suite.
- No em-dashes anywhere, and no mention of any AI tool.

## Review Focus

1. A link with a query, a fragment, a trailing slash, an upper-case host or no `www`: read as the same site (Task 1).
2. A name with HTML entities or stray whitespace (`Tom &amp; Jerry&#39;s  Reef `): filled as the diver would read it (Task 1).
3. Coordinates of exactly 0, 0, a locator's stand-in for "unknown": no position, the name still fills (Task 1).
4. A page that answers 200 for a different site than the one asked: unreadable, nothing filled (Task 1).
5. The sheet closed, or Fill pressed twice, while a read runs: one request, and nothing filled after closing (Task 5).

---

### Task 1: Read the pasted text and the page

**Files:**
- Create: `lib/features/dive_sites/domain/entities/ssi_dive_site.dart`
- Create: `lib/features/dive_sites/domain/services/ssi_site_reference.dart`
- Create: `lib/features/dive_sites/data/services/ssi_site_page_reader.dart`
- Test: `test/features/dive_sites/domain/services/ssi_site_reference_test.dart`
- Test: `test/features/dive_sites/data/services/ssi_site_page_reader_test.dart`

**Interfaces:**
- Produces:
  - `class SsiDiveSite extends Equatable { const SsiDiveSite({required this.id, this.name, this.location, required this.pageUrl}); final String id; final String? name; final GeoPoint? location; final Uri pageUrl; }` (`GeoPoint` from `dive_site.dart`)
  - `String? ssiSiteIdOf(String text)`: the site's digits, or null when [text] is neither a number nor an SSI dive site link.
  - `Uri ssiSitePageUrl(String id)`: `https://www.scubago.com/en/explore/divesite/<id>`.
  - `bool isSsiHost(Uri url)`: `https` and host `scubago.com` or `www.scubago.com`, case ignored.
  - `SsiDiveSite? readSsiSitePage(String html, {required String id})`: null when the page holds no readable place for [id].

- [ ] **Step 1: Write the failing reference tests**

`ssiSiteIdOf` returns `'107845'` for each of:
`'107845'`, `'  107845\n'`,
`'https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845'`,
`'http://scubago.com/explore/divesite/107845'`,
`'https://WWW.Scubago.com/de/explore/divesite/laje-dois-irmos-107845/?utm=x#top'`.

It returns null for each of: `''`, `'   '`, `'abc'`, `'12 34'`, `'-5'`, `'1.5'`,
a number of more than 12 digits,
`'https://www.scubago.com.example/en/explore/divesite/x-107845'`,
`'https://evil.example/?u=https://www.scubago.com/en/explore/divesite/x-107845'`,
`'https://www.scubago.com/en/explore/destination/brazil-9749765'`,
`'https://www.scubago.com/en/explore/divesite/laje-dois-irmos'`,
`'ftp://www.scubago.com/en/explore/divesite/x-107845'`,
`'https://www.divessi.com/en/locator/divesites'`.

`ssiSitePageUrl('107845').toString()` is `'https://www.scubago.com/en/explore/divesite/107845'`.
`isSsiHost` is true for `https://scubago.com/x` and `https://WWW.SCUBAGO.COM/x`, false for `http://www.scubago.com/x` and `https://www.scubago.com.example/x`.

- [ ] **Step 2: Run them, expect a compile failure**

Run: `flutter test test/features/dive_sites/domain/services/ssi_site_reference_test.dart`

- [ ] **Step 3: Implement the entity and `ssi_site_reference.dart`**

A link is read with `Uri.tryParse`; the path segments must hold `explore` directly followed by `divesite` directly followed by one segment whose trailing run of digits (1 to 12) is the id; empty trailing segments are dropped. Leading zeros are kept as typed.

- [ ] **Step 4: Run the reference tests, expect PASS**

- [ ] **Step 5: Write the failing page reader tests**

A helper `page(String jsonLd)` wraps a block in `<html><head><script type="application/ld+json">...</script></head><body></body></html>`. The real block, as SSI served it on 2026-12-25, is the first fixture:

```json
{"@type":"Place","@id":"https://www.scubago.com/explore/divesite/laje-dois-irmos-107845","name":"Laje Dois Irmãos","url":"https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845","geo":{"@type":"GeoCoordinates","latitude":-3.8481,"longitude":-32.4408},"description":"A point much visited by accredited divers.","image":"https://cdn.divessi.com/cached/divesites/10/78/45/images/x.png/800.jpg","containedInPlace":{"@type":"Place","name":"Fernando de Noronha","url":"https://www.scubago.com/en/explore/destination/fernando-de-noronha-9749789"},"@context":"https://schema.org"}
```

- the real block, `id: '107845'`: name `'Laje Dois Irmãos'`, location `GeoPoint(-3.8481, -32.4408)`, `pageUrl` the block's `url`
- the place inside a top-level list, and inside `{"@graph": [...]}`, beside a `BreadcrumbList`: read the same
- `"@type": ["Place", "TouristAttraction"]`: read
- two script blocks, the first not JSON at all: the second is read
- latitude and longitude as the strings `"-3.8481"` and `"-32.4408"`: read
- no `geo`, latitude `91`, longitude `-181`, only one of the pair, or `0` and `0`: location null, name kept
- name `' Tom &amp; Jerry&#39;s  Reef '`: `"Tom & Jerry's Reef"`
- no `name` and no `geo`: null
- `url` on another host, or missing: `pageUrl` is `ssiSitePageUrl(id)`
- `url` and `@id` both naming site `64407` while `id` is `'107845'`: null
- a page with no block, an empty string, and a top-level `Place` whose `url` is an SSI destination page (`.../explore/destination/fernando-de-noronha-9749789`): null
- `<SCRIPT TYPE='application/ld+json'>` (case and single quotes): read

- [ ] **Step 6: Run them, expect a compile failure**

Run: `flutter test test/features/dive_sites/data/services/ssi_site_page_reader_test.dart`

- [ ] **Step 7: Implement `readSsiSitePage`**

Blocks are found with a case-insensitive, dot-all `RegExp` over `<script ... type=("|')application/ld+json("|') ...>(body)</script>`; a body that is not JSON is skipped. Candidates are the decoded value, the items of a top-level list, and the items of `@graph`; the first whose `@type` is or contains `Place` and that yields a name or a location wins. When `url`, else `@id`, is on an SSI host, `ssiSiteIdOf` of it must be [id], or the candidate is skipped; a place naming no SSI address is taken as the page's own. Names are entity-decoded (`&amp; &lt; &gt; &quot; &#39; &apos;` and numeric `&#N;` / `&#xN;`), then runs of whitespace become one space and the ends are trimmed; an empty name is none.

- [ ] **Step 8: Run both test files, expect PASS**

- [ ] **Step 9: Commit**

```bash
git add lib/features/dive_sites/domain/entities/ssi_dive_site.dart lib/features/dive_sites/domain/services/ssi_site_reference.dart lib/features/dive_sites/data/services/ssi_site_page_reader.dart test/features/dive_sites/domain/services/ssi_site_reference_test.dart test/features/dive_sites/data/services/ssi_site_page_reader_test.dart
git commit -m "feat(dive-sites): read an SSI dive site link and its page"
```

---

### Task 2: Fetch the page

**Files:**
- Create: `lib/features/dive_sites/data/services/ssi_site_fetch_service.dart`
- Create: `lib/features/dive_sites/presentation/providers/ssi_site_fetch_providers.dart`
- Test: `test/features/dive_sites/data/services/ssi_site_fetch_service_test.dart`
- Test: `test/features/dive_sites/presentation/providers/ssi_site_fetch_providers_test.dart`

**Interfaces:**
- Consumes: `ssiSitePageUrl`, `isSsiHost`, `readSsiSitePage`, `SsiDiveSite` (Task 1).
- Produces:
  - `sealed class SsiSiteFetch`; `class SsiSiteFound extends SsiSiteFetch { const SsiSiteFound(this.site); final SsiDiveSite site; }`; `class SsiSiteNotFound extends SsiSiteFetch { const SsiSiteNotFound(); }`; `class SsiSiteFetchFailed extends SsiSiteFetch { const SsiSiteFetchFailed(); }`
  - `class SsiSiteFetchService { SsiSiteFetchService({required http.Client client, Duration timeout = const Duration(seconds: 10)}); Future<SsiSiteFetch> fetch(String id); }`
  - `final ssiSiteFetchServiceProvider = Provider.autoDispose<SsiSiteFetchService>(...)`, over `createPlatformHttpClient()`, closing the client on dispose.

- [ ] **Step 1: Write the failing service tests**

Over a `MockClient` that records each request:

- a 200 with the Task 1 page: `SsiSiteFound` with that site; exactly one request, a GET of `https://www.scubago.com/en/explore/divesite/107845`, `followRedirects` false, header `User-Agent` equal to `LocationService.userAgent`
- 302 with `location: /en/404`: `SsiSiteNotFound`, one request
- status 404, and status 410: `SsiSiteNotFound`
- 302 to `https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845`, which answers 200 with the page: `SsiSiteFound`, two requests, the second to that address
- 302 to `https://evil.example/x`, and 302 to `http://www.scubago.com/x`: `SsiSiteFetchFailed`, and no request to that address
- four redirects in a row on the SSI host: `SsiSiteFetchFailed` after 4 requests (the first and 3 hops)
- a 302 with no `location`: `SsiSiteFetchFailed`
- 200 with a page that has no place: `SsiSiteFetchFailed`
- status 500, and 403: `SsiSiteFetchFailed`
- the client throwing `http.ClientException('x')`: `SsiSiteFetchFailed`
- an answer that never comes, under `fakeAsync` with `timeout: const Duration(seconds: 10)`: `SsiSiteFetchFailed` once 10 seconds have elapsed
- bytes that are not valid UTF-8 around a readable block: still `SsiSiteFound`
- with `LoggerService` output captured the way `osm_place_search_service_test.dart` does it, a failed fetch of `'107845'` logs a reason and the log holds neither `107845` nor `scubago.com/en/explore`

- [ ] **Step 2: Run them, expect a compile failure**

Run: `flutter test test/features/dive_sites/data/services/ssi_site_fetch_service_test.dart`

- [ ] **Step 3: Implement the service**

Each hop is an `http.Request('GET', url)` with `followRedirects = false`, sent with `client.send` and read with `http.Response.fromStream`, the pair under one `timeout`. Statuses 301, 302, 303, 307 and 308 are redirects; the target is `url.resolve(location)`; a target whose last non-empty path segment is `404` is not found, checked before the host. The body is `utf8.decode(bodyBytes, allowMalformed: true)`. Every `Exception` ends as `SsiSiteFetchFailed`, logged as a reason only, in the style of `OsmPlaceSearchService._reasonOf`.

- [ ] **Step 4: Run the service tests, expect PASS**

- [ ] **Step 5: Write the provider test, then the provider**

Mirrors `test/features/dive_centers/presentation/providers/osm_place_search_providers_test.dart` if that file exists, else: a `ProviderContainer` read gives an `SsiSiteFetchService`, and it is the same instance while a listener holds it.

Run: `flutter test test/features/dive_sites/presentation/providers/ssi_site_fetch_providers_test.dart`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add lib/features/dive_sites/data/services/ssi_site_fetch_service.dart lib/features/dive_sites/presentation/providers/ssi_site_fetch_providers.dart test/features/dive_sites/data/services/ssi_site_fetch_service_test.dart test/features/dive_sites/presentation/providers/ssi_site_fetch_providers_test.dart
git commit -m "feat(dive-sites): fetch a dive site's page from SSI's locator"
```

---

### Task 3: Fill the sitting

**Files:**
- Create: `lib/features/dive_sites/presentation/editing/site_ssi_fill.dart`
- Modify: `lib/features/dive_sites/presentation/editing/site_coordinate_rows.dart` (pass `onHalfTyped` to `CoordinateFieldGroup`; clear it in `dispose`)
- Test: `test/features/dive_sites/presentation/editing/site_ssi_fill_test.dart`

**Interfaces:**
- Consumes: `SsiDiveSite` (Task 1); `moveSiteTo`, `applyPlaceLookup` (`site_location_rules.dart`); the fields of `site_plain_fields.dart`; `PlaceLookup`.
- Produces:
  - `void rememberSiteHalfTypedCoordinates(EditSession<DiveSite> session, bool halfTyped)`
  - `bool siteTakesSsiPosition(EditSession<DiveSite> session)`: no position in the sitting and no half-typed coordinates.
  - `class SiteSsiFill { int get count; bool get filledPosition; bool get filledWebsite; void undo(); }`
  - `SiteSsiFill fillSiteFromSsi(EditSession<DiveSite> session, SsiDiveSite site, {PlaceLookup? place})`

- [ ] **Step 1: Write the failing tests**

Sessions come from `RecordEditController<DiveSite>(onSave: (_) async {})..unlock(site)`, as `site_editor_harness.dart` makes them. With `ssi = SsiDiveSite(id: '107845', name: 'Laje Dois Irmãos', location: GeoPoint(-3.8481, -32.4408), pageUrl: <the page url>)` and `place = PlaceLookup(country: 'Brazil', countryCode: 'BR', region: 'Pernambuco', locality: 'Fernando de Noronha', bodyOfWater: 'Atlantic Ocean')`:

- a new, empty site: name, location and website are set; country `'Brazil'`, code `'BR'`, region, city and body of water are set; `count` is 7 (name, position, website and four place names; the country's code is not counted); `filledPosition` and `filledWebsite` are true
- a site named `'My reef'`: the name stays, `count` is 6
- a site with a position: position and every place name stay as they were even with [place] given; `count` counts only name and website; `filledPosition` false
- a site with website `'https://example.org'`: it stays; `filledWebsite` false
- half-typed coordinates remembered: `siteTakesSsiPosition` false, the position is not set, no place names
- [ssi] with no location: name and website only, no place names even with [place] given
- [ssi] with no name: the name stays blank
- a site with country `'Brasil'` already: the country stays, the other place names fill
- nothing to fill: `count` 0 and `undo` changes nothing
- `undo` after the first case puts all eight fields back to empty
- `undo` after the diver then typed a name: the typed name stays, the rest go back
- `undo` after half-typed coordinates were remembered since the fill: the position stays
- the `SiteCoordinateRows` widget, pumped with `pumpSiteEditor`: typing `'12'` in the latitude input alone makes `siteTakesSsiPosition` false; clearing it makes it true again

- [ ] **Step 2: Run them, expect a compile failure**

Run: `flutter test test/features/dive_sites/presentation/editing/site_ssi_fill_test.dart`

- [ ] **Step 3: Implement `site_ssi_fill.dart` and the rows' signal**

Each write is tracked the way `fillDiveCenterFrom` does it (`dive_center_autofill.dart`): the field's value and `fieldRevisionOf` before, the revision after, an undo that only runs while the revision is still the one the fill left. The position goes through `moveSiteTo(session, point, place: place)`; the place fields' revisions (`siteCountryField`, `siteCountryCodeField`, `siteRegionField`, `siteCityField`, `siteBodyOfWaterField`) are compared before and after to learn which it wrote. An altitude found for the position is left alone by `undo`: `scheduleAltitudeAfterMove` already drops an answer for a position the site has left.

- [ ] **Step 4: Run the tests, expect PASS**

Also run: `flutter test test/features/dive_sites/presentation/editing/site_location_card_editor_test.dart`
Expected: PASS (the rows changed)

- [ ] **Step 5: Commit**

```bash
git add lib/features/dive_sites/presentation/editing/site_ssi_fill.dart lib/features/dive_sites/presentation/editing/site_coordinate_rows.dart test/features/dive_sites/presentation/editing/site_ssi_fill_test.dart
git commit -m "feat(dive-sites): fill a site's empty details from an SSI dive site"
```

---

### Task 4: Strings

**Files:**
- Modify: `lib/l10n/arb/app_en.arb` and the 11 other `app_*.arb`
- Regenerate: `lib/l10n/arb/app_localizations*.dart`

**Interfaces:**
- Produces these getters on `AppLocalizations`, with this English:

| Key | English |
| --- | --- |
| `diveSites_edit_gps_fromSsi` | `From SSI` |
| `diveSites_ssiFill_title` | `Fill from SSI` |
| `diveSites_ssiFill_field` | `Link or dive site ID` |
| `diveSites_ssiFill_hint` | `Paste a link to the site's page on scubago.com, SSI's dive site locator, or the number at the end of it.` |
| `diveSites_ssiFill_submit` | `Fill` |
| `diveSites_ssiFill_reading` | `Reading the page from SSI` |
| `diveSites_ssiFill_notALink` | `That isn't an SSI dive site link or number` |
| `diveSites_ssiFill_notFound` | `SSI has no dive site with that number` |
| `diveSites_ssiFill_failed` | `Couldn't read the page from SSI` |
| `diveSites_ssiFill_filled(int count)` | `{count, plural, =1{1 detail filled in} other{{count} details filled in}}` |
| `diveSites_ssiFill_nothingToFill` | `Nothing new to fill in` |

Undo is the existing `diveSites_list_merge_undo`; Try again is the existing `recordEdit_tryAgain`.

- [ ] **Step 1: Add the keys to `app_en.arb`**

Inserted textually beside `diveSites_edit_gps_pickFromMap`, each with an `@key` description, and the plural with `"placeholders": {"count": {"type": "int"}}`. Never a JSON round trip of the file.

- [ ] **Step 2: Add the translations to the 11 other ARBs**

Inserted textually after each file's own `diveSites_edit_gps_pickFromMap` line, with no `@key` entries. `diveSites_ssiFill_filled` and `diveSites_ssiFill_nothingToFill` take each locale's existing `diveCenters_search_filled` and `diveCenters_search_nothingToFill` values, word for word (Arabic keeps its two, few and many branches). `SSI` and `scubago.com` stay as they are. German addresses the diver as du.

- [ ] **Step 3: Check and generate**

Run: `python3.14 -c "import json,glob; [json.load(open(f, encoding='utf-8')) for f in glob.glob('lib/l10n/arb/app_*.arb')]"` (no output), then `git diff --numstat -- lib/l10n/arb/*.arb` (12 added and 0 removed in each of the 11; more in `app_en.arb` for the descriptions), then `flutter gen-l10n`, then `grep -A1 "get diveSites_edit_gps_fromSsi" lib/l10n/arb/app_localizations_de.dart` (not the English).

- [ ] **Step 4: Run the string guards by path**

Run: `flutter test test/l10n/arb_parity_test.dart test/l10n/untranslated_english_values_test.dart test/l10n/german_informal_address_test.dart test/l10n/spanish_portuguese_diacritics_test.dart test/l10n/italian_accents_test.dart test/l10n/arb_diacritics_test.dart test/l10n/arabic_plural_categories_test.dart test/l10n/arb_no_duplicate_keys_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/l10n/arb
git commit -m "i18n(dive-sites): strings for From SSI"
```

---

### Task 5: The sheet

**Files:**
- Create: `lib/features/dive_sites/presentation/widgets/site_ssi_fill_sheet.dart`
- Test: `test/features/dive_sites/presentation/widgets/site_ssi_fill_sheet_test.dart`

**Interfaces:**
- Consumes: `ssiSiteIdOf` (Task 1); `ssiSiteFetchServiceProvider`, `SsiSiteFetch` and its three cases (Task 2); `locationServiceProvider`, `placeNameLanguageProvider`; the Task 4 strings.
- Produces:
  - `typedef SiteSsiFillPick = ({SsiDiveSite site, PlaceLookup? place});`
  - `Future<SiteSsiFillPick?> showSiteSsiFillSheet(BuildContext context, {required bool lookUpPlace})`: `showModalBottomSheet`, `isScrollControlled`, `useSafeArea`, `showDragHandle`, as `showDiveCenterSearchSheet`.
  - `class SiteSsiFillSheet extends ConsumerStatefulWidget { const SiteSsiFillSheet({super.key, required this.lookUpPlace}); }`
  - Keys: `ValueKey('site-ssi-fill-field')`, `ValueKey('site-ssi-fill-submit')`, `ValueKey('site-ssi-fill-retry')`.

- [ ] **Step 1: Write the failing widget tests**

The sheet is opened from a button in a `MaterialApp` inside a `ProviderScope` that overrides `ssiSiteFetchServiceProvider` with a fake recording each `fetch(id)` and answering from a `Completer`, and `locationServiceProvider` with a fake geocoder like `_Geocoder` in `site_location_lookup_test.dart`.

- opened: the title, the field with the keyboard focus, the hint, and Fill disabled while the field is blank
- `'hello'` then Fill: `diveSites_ssiFill_notALink` shows, the fake was never asked; editing the field clears the message
- a link then Fill: the fake is asked for `'107845'`; while it waits the field and Fill are disabled and `diveSites_ssiFill_reading` shows
- Enter in the field does what Fill does
- `SsiSiteNotFound`: `diveSites_ssiFill_notFound` shows, the sheet stays, no Try again
- `SsiSiteFetchFailed`: `diveSites_ssiFill_failed` and Try again; Try again asks for what the field says by then
- `SsiSiteFound` with `lookUpPlace: true`: the geocoder is asked once, at the site's position, in the place name language; the sheet pops with the site and the place
- `SsiSiteFound` with `lookUpPlace: false`, and a found site with no location: the geocoder is not asked; the pick's place is null
- a geocoder that throws: the sheet still pops with the site and a null place
- Fill pressed, the sheet dismissed, then the fake answers found: nothing is thrown and nothing pops a second route
- at 320 logical pixels wide with a 200 character link in the field: no overflow error

- [ ] **Step 2: Run them, expect a compile failure**

Run: `flutter test test/features/dive_sites/presentation/widgets/site_ssi_fill_sheet_test.dart`

- [ ] **Step 3: Implement the sheet**

Layout and padding follow `DiveCenterSearchSheet`: the title in `titleLarge`, the `TextField` (`keyboardType: TextInputType.url`, `autofocus`, `textInputAction: TextInputAction.go`) with Fill as a `FilledButton` beside it in a `Row`, the hint in `bodySmall`, then one status line read out as a live region: the progress line, or the message in the theme's `error` colour with Try again under the failed one. A counter drops the answer to an older read, as `_searches` does there.

- [ ] **Step 4: Run the tests, expect PASS**

- [ ] **Step 5: Commit**

```bash
git add lib/features/dive_sites/presentation/widgets/site_ssi_fill_sheet.dart test/features/dive_sites/presentation/widgets/site_ssi_fill_sheet_test.dart
git commit -m "feat(dive-sites): a sheet that reads a dive site from SSI"
```

---

### Task 6: The button on the Location card

**Files:**
- Create: `lib/features/dive_sites/presentation/editing/site_ssi_fill_button.dart`
- Modify: `lib/features/dive_sites/presentation/editing/site_location_card_editor.dart` (the `Wrap` of position buttons, about line 313; a new `offerSsiFill` argument)
- Test: `test/features/dive_sites/presentation/editing/site_ssi_fill_button_test.dart`

**Interfaces:**
- Consumes: `showSiteSsiFillSheet`, `SiteSsiFillPick` (Task 5); `fillSiteFromSsi`, `siteTakesSsiPosition` (Task 3); `RecordEditScope.maybeOf<DiveSite>(context)` and its `openCard(String cardId, {bool focus})`; `siteWebsiteField.cardId`.
- Produces:
  - `class SiteSsiFillButton extends StatelessWidget { const SiteSsiFillButton({super.key, required this.session, required this.enabled, required this.onMoved}); final EditSession<DiveSite> session; final bool enabled; final ValueChanged<GeoPoint> onMoved; }`, key `ValueKey('site-edit-from-ssi')`.
  - `SiteLocationCardEditor({..., this.offerSsiFill})`, `final bool? offerSsiFill;`, null meaning `!HostPlatform.isWeb`.

- [ ] **Step 1: Write the failing widget tests**

`SiteLocationCardEditor` pumped through `pumpSiteEditor`, with `ssiSiteFetchServiceProvider`, `locationServiceProvider` and `elevationServiceProvider` overridden.

- a new site: "From SSI" follows "Pick from Map" in the same `Wrap`, as a `TextButton` with an icon
- `offerSsiFill: false`: no such button
- tap, a link, Fill, found with a place: the sitting holds the name, the position, the website and the place names; a snack bar reads `diveSites_ssiFill_filled(7)` with Undo; after 2 seconds the elevation fake was asked once, for that position
- Undo on that snack bar: the sitting is empty again
- a site that already has every detail: the snack bar reads `diveSites_ssiFill_nothingToFill` and has no action
- a site with a position: the sheet is opened with `lookUpPlace` false (the geocoder fake is never asked)
- the website was filled and the page's controller had the Contact card closed: `controller.openCardIds` then holds `siteWebsiteField.cardId`
- the sitting ended (`controller.dispose()` or a lock) while the sheet was open, then found: nothing is written and nothing throws
- while "Use My Location" is busy (a geocoder held by a `Completer`): the button is disabled
- at 320 logical pixels wide the three buttons wrap with no overflow error

- [ ] **Step 2: Run them, expect a compile failure**

Run: `flutter test test/features/dive_sites/presentation/editing/site_ssi_fill_button_test.dart`

- [ ] **Step 3: Implement the button and place it**

The handler follows `DiveCenterSearchButton._search`: take the messenger and `l10n` first, drop the focus, open the sheet with `lookUpPlace: siteTakesSsiPosition(session)`, and return when there is no pick or the session is disposed or frozen. A place is passed to the fill only while `siteTakesSsiPosition` still holds. Then `onMoved` when the position was filled, the Contact card opened with `focus: false` when the website was, and the snack bar (`persist: false`). In the editor it is the third child of the `Wrap`, `enabled: !_busy`, `onMoved: _moved`, style and icon size as its two neighbours (`Icons.link`, size 16).

- [ ] **Step 4: Run the tests, expect PASS**

Also run: `flutter test test/features/dive_sites/presentation/editing/site_location_card_editor_test.dart test/features/dive_sites/presentation/editing/site_location_lookup_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/features/dive_sites/presentation/editing/site_ssi_fill_button.dart lib/features/dive_sites/presentation/editing/site_location_card_editor.dart test/features/dive_sites/presentation/editing/site_ssi_fill_button_test.dart
git commit -m "feat(dive-sites): From SSI on the Location card"
```

---

### Task 7: Privacy policy and guides

**Files:**
- Modify: `PRIVACY.md` (a section after "Searching for a dive center's details")
- Modify: `docs/user/dive-sites.md` ("Location (GPS coordinates)")
- Modify: `docs/developer/play-production-access.md` (the summary table near line 61 and the Appendix A table near line 1040)
- Modify: `docs/design/specs/2026-12-25-site-fill-from-ssi-design.md` (the place names the lookup fills are country, region, city and body of water; the island is not one of them)

- [ ] **Step 1: Write them**

`PRIVACY.md`, a `### Filling a dive site from SSI` section: From SSI, on a site's Location card, asks scubago.com, SSI's dive site locator, for one dive site's public page. It sends the site's number, taken from the link or number entered, and nothing else: nothing about the diver or their dives, and nothing while typing. scubago.com sees that number and the IP address the request came from. If the site has no position yet, the position SSI gives is then looked up on OpenStreetMap Nominatim for its place names, as any position is. Not available in the web app.

`docs/user/dive-sites.md`: "Two quick-capture buttons" becomes three, with a **From SSI** bullet: what to paste, what is filled and that nothing typed is replaced, Undo, and that it is not in the web app.

`play-production-access.md`: a `www.scubago.com` row in both tables: the SSI dive site number the user entered; when the user taps Fill in From SSI.

- [ ] **Step 2: Check the docs**

Run: `python3.14 scripts/checks/check_docs_links.py`
Expected: every line ends `ok`

- [ ] **Step 3: Commit**

```bash
git add PRIVACY.md docs/user/dive-sites.md docs/developer/play-production-access.md docs/design/specs/2026-12-25-site-fill-from-ssi-design.md
git commit -m "docs(dive-sites): From SSI in the privacy policy and the guides"
```

---

### Task 8: Whole-change checks

- [ ] **Step 1:** `dart format .` then `git status --porcelain` (only `test/_pr_shots/` untracked; commit any reformatted file with the task it belongs to)
- [ ] **Step 2:** `flutter analyze` with the throwaway `test/_pr_shots/` folder still present. Expected: `No issues found!`
- [ ] **Step 3:** every test file this plan created or named, in one `flutter test <paths>` run. Expected: PASS
- [ ] **Step 4:** the after screenshots from `test/_pr_shots/ssi_shots_test.dart` with `--dart-define=STAGE=after`: the Location card at phone and desktop width, and the sheet empty, reading, and with each of the three messages. Copy them to the scratchpad, then delete `test/_pr_shots/`.
