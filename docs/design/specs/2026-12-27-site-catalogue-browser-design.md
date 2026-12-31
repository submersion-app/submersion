# Site catalogue browser, lake map entry points and lake pack releases

Date: 2026-12-27. Release: v1.9.0. Status: approved 2026-12-27.

## Intent

The dive sites map carries a cube button that opens a list of lakes for the 3D
lake map. It is out of place there: it is one button for one data set, on a
toolbar whose other buttons act on the map itself. The lake map also says "3D"
in every label, which is implied and need not be said.

The app has two built-in catalogues of places to dive, and neither can be
browsed:

- the site catalogue (21,095 records: 4,090 dive sites and 17,005 wreck and
  reef register records), reachable only through map pins and a search-only
  "Import Dive Site" page;
- the lake pack (1,954 lakes), reachable through that cube button and, as a
  list of every lake grouped by country, in Settings > Data > Offline maps.

This design gives both one home, a site catalogue browser, and moves the lake
map's entry point into it. It also gives the lake pack's repository real
releases, so the app can follow `releases/latest` as it does for its other
data packs.

## Goals

1. A site catalogue browser at `/sites/catalogue` with three sections: dive
   sites, wrecks and reefs, lakes. Browse by country and region, search across
   all three.
2. The lake map button leaves the dive sites map (all three places).
3. The "Open in the 3D lake map" link leaves the dive site 3D view.
4. "3D" leaves every lake map label, in all 12 languages and the user guide.
5. Settings > Data > Offline maps lists only the lakes on the device, and
   links to the browser for the rest.
6. `submersion-app/submersion-bathymetry-pack` publishes date-tagged full
   releases, and the app reads the latest one.

## Non-goals

- A map inside the browser. The dive sites map already shows the catalogue
  pins and the lake outlines.
- Sorting or filtering records by depth, type or source.
- A list of the diver's sites in a lake inside the site 3D view (considered,
  left out by decision).
- Moving the lake archives off GitHub to object storage. The manifest keeps
  absolute archive URLs, so that can follow later with no app change.
- Changes to the lake map page itself beyond its wording.
- An "update available" notice for the lake pack.

## Anti-goals

- Settings must not hold a list of the whole lake catalogue again, grouped or
  not.
- The dive sites map must not get a new dedicated button for one data set.
- No lake map label may say "3D", in any language.
- The app must never point at `releases/latest` of the pack before a dated
  release exists there: the lake map would go blank for everyone.

## Constraints

- Scale, both ends. A diver may have 5 sites or thousands. The catalogue's
  largest groups: United States wrecks 7,202 (Florida alone 3,533), Germany
  lakes about 1,055, Germany dive sites 430. Smallest: countries with one
  record. 332 dive sites and 1,512 register records have no region; 30
  register records have no country.
- Depths are shown in the active diver's unit.
- The lake map is not offered in a browser build, and not on a device without
  Flutter GPU (`lakeMapUsableProvider`). The site catalogue is offered
  everywhere.
- The browser is read-only apart from "Add to my sites" on the record page,
  which already hides itself in a view-only browser (`offersLogbookChanges`).
  So the browser is open in view-only mode and in demo mode.
- Test builds already released read
  `releases/download/v0/manifest.json` of the pack. That file and every
  archive it names must keep working (the pack's design keeps it in step
  with each release).
- UI styling follows `docs/developer/ui-conventions.md`. Files stay under 800
  lines. Paths are built with `p.join`.
- Lake pack archives total 5.2 GB (largest 272 MB). GitHub allows 1,000
  assets per release.

## Approaches

### The browser

1. **New browser page modelled on the equipment catalogue browser (chosen).**
   A new page at `/sites/catalogue` whose section, country, region and search
   words live in the address, as `/equipment/catalogue` keeps `type`, `maker`
   and `q`. Reuses the catalogue record page, the adoption path, the lake
   country grouping and the lake download row. The Import page and the lake
   list page are deleted and their addresses redirect. Most new code, and the
   catalogue needs new reads, but it gives one place, one search, working back
   and deep links, and matches a pattern the app has.
2. **Extend the Import page in place.** Less new code and no entry point
   changes, but the page is 608 lines built around one search-and-import
   state with nothing in the address; browsing would be bolted on and it
   would pass the 800-line limit.
3. **A hub of three lists.** Least work, but three screens that behave
   differently and no single search; it moves the lake entry without giving a
   catalogue browser.

Eric chose 1.

Within 1, drill-down pages (section, then country, then region, then records)
were chosen over fold-open groups on one page: folding suits ten countries of
lakes but becomes a three-deep accordion for 177 countries with regions.

### The offline lake list

1. **Downloads move into the browser; Settings lists only what is on the
   device (chosen).** Removes the second copy of the lake catalogue.
2. Keep the whole list in Settings, grouped by country with a search (PR
   #6208, merged on 2026-12-27 while this design was being written). Usable,
   but still a duplicate of the browser.

Eric chose 1. What #6208 added is reused, not thrown away: see "Settings >
Data > Offline maps" below.

### The lake map link on a dive site's 3D view

The site view and the full lake map use the same renderer on the same
whole-lake terrain, with the same legend and credit. The lake map added a
list of the diver's sites in the lake, a controls sheet and a start-view
button, and lacked the overlay switches. Open PR #6215 brings the controls to
every 3D terrain view.

1. **Remove the link and add nothing (chosen).**
2. Remove it and add the site list to the site view.
3. Keep it, renamed without "3D".

Eric chose 1.

### Lake pack releases

1. **Dated pack releases over archive stores (chosen).** Archive files stay in
   store releases that never change; small date-tagged full releases hold the
   manifest and notes; the catalogue is committed and reviewed; a workflow
   checks and publishes.
2. Promote `v0` in place to a full release. A release in name only: no
   history, notes or rollback.
3. Move archives to object storage. Solves the asset limit and CORS, costs
   hosting to pay for and run. Left for later.

Eric chose 1, and then asked for the most robust way to do it. The scope he
chose (releases, independence from one machine, builds in CI) is in the
pack's own design.

## Design: the app

### Routes

| Address | Opens |
| --- | --- |
| `/sites/catalogue` | The browser. Query: `section` (`sites`, `wrecks`, `lakes`; default `sites`), `country` (ISO code, or `other`), `region` (a region name, or `other`), `q` (search words) |
| `/sites/catalogue/:catalogueId` | The catalogue record page, unchanged, now a child of the browser route |
| `/sites/lakes/:waterId` | The lake map page, unchanged |
| `/sites/import` | Redirects to `/sites/catalogue`, carrying `q` |
| `/sites/lakes` | Redirects to `/sites/catalogue?section=lakes` |

`/sites/import` leaves the view-only sealed routes and the demo sealed
routes; `/sites/catalogue` joins the view-only open routes. Literal routes
stay ahead of `:siteId`. The `/sites/lakes` redirect is a sibling of
`lakes/:waterId`, not its parent: a parent's redirect also runs for its
children and would send every lake map to the browser.

### The browser page

**Phone.** One level per screen; the system back button goes up one level.

1. *Top level.* App bar "Site catalogue". A search field ("Search the
   catalogue"). Three section chips with counts: "Dive sites", "Wrecks and
   reefs", "Lakes". Under them, the chosen section's countries, by localized
   name, each with its record count.
2. *Country.* Title is the country. A line naming the section and count. Its
   regions with counts, by name, "Other" last for records with no region. A
   country with 50 records or fewer in the section, or with no regions at
   all, skips this level and lists its records. So does a country whose
   records all share one region (Guernsey's wrecks are all in Sark): a list
   of one region is no choice. (Added in review.)
3. *Records.* Title is the region (or the country). A field that narrows this
   list ("Search in New Jersey"). Records by name, built lazily.

Lakes have no region level: country, then lakes.

**Record row (dive sites, wrecks and reefs).** Kind glyph
(`catalogue_kind_glyph.dart`), name, a place line (locality or body of water,
whichever the record has) and the maximum depth in the diver's unit when
known, and an "In my sites" mark when one of the diver's sites has this
`catalogueId`. Long names ellipsize on one line. A tap opens the record page;
on a record the diver already has, it opens their own site
(`/sites/<id>`), as the Import page does today, because the record page
replaces itself with that site and would replace the browser with it. Rows
carry no add button; adding is on the record page.

Browse lists show every record, so the counts on country and region rows
are exact. The position rule that hides a record near one of the diver's
hand-made sites (`offerableCatalogueSites` with `byPosition`) is not applied
here: this is the catalogue itself, not an offer of sites to add.

**Lake row.** Name; a second line with "N of your sites" when the diver has
sites in the lake, and the archive size; a trailing download control with the
states the offline section has today (download, progress with stop, stopped
with resume, offline, outdated). It is built on `LakeOfflineTile`, the row
#6208 split out. A lake country row adds how many of its lakes are offline or
unfinished, the summary #6208 gave its country headers. A tap on the row opens the lake map
(`/sites/lakes/:waterId`). A border lake appears under every country it
touches, as today.

**Search.** At the top level, `q` searches all three sections and shows the
results grouped by section, each group capped (50, as the Import page caps
today) with the existing "showing the first N" line when cut. Dive sites and
wrecks match on name and place as `SiteCatalogue.search` does; lakes match on
lake name and country name, ignoring case and accents. Inside a country or
region, `q` narrows that list only. No results shows a plain message naming
the words.

A lake is found when every word is in its name or in its country's name, in
any order, and a country named by the whole search in any language lists all
of its lakes (from four characters on: shorter text is a country code at
most, and more often the start of a lake's name). (Changed in review: the
first build matched the typed text as one phrase, as `searchLakeGroups` did
for the Offline maps list, so "lac gerardmer" found no "Lac de Gérardmer"
beside dive sites that match word by word; and it read a country's name in
the app's language only.)

The field that narrows a country's or a region's list matches every word in
a record's name, locality, island or body of water, and in its region when
the list spans regions. It never matches the country, or the region of a
list that is for one. (Changed in review: the first build matched the whole
search text, which holds the country and the region every row of the list
shares, so "king" kept all 312 wrecks of Kent, United Kingdom.)

An address that names a country and carries `q` lists that country's
matching records, from all its regions, also where the country would list
its regions first: a list of regions has nothing the words could narrow.
(Added in review.)

A search asks nothing of the lake pack. The lakes it lists are the ones the
device already knows, and each row shows its offline copy as the device
knows it (`LakeOfflineTile.knownOnly`), so a diver looking for a dive site
starts no check of the published release. A download or a removal from
such a row still checks. (Added in review: the row's own reads of what is
on the device went through the pack's manifest, which starts a due check.)

**Wide windows.** The list levels sit in a left pane at the width of the
app's other list panes; the chosen record's page shows on the right, as the
equipment browser shows a model. With nothing chosen the right side shows a
short prompt. The chosen record is widget state, not part of the address, as
in the equipment browser. A lake opens its lake map as a full page.

**States.**

- Catalogue still importing on first launch: a spinner in place of the
  list, and the section chips without their counts. (Changed while
  building: a spinner, not a message.)
- Lakes in a build without the lake map (`lakeMapOfferedProvider` false, the
  web included): no "Lakes" chip, and `section=lakes` shows dive sites.
- Lakes on a device that has the lake map but cannot draw it
  (`lakeMapUsableProvider` false): the section is listed all the same, and a
  lake's row downloads but opens nothing. Its downloads serve the 3D seascape
  and the depth contours there, and Offline maps no longer lists the lakes to
  download. (Changed in review: the first build hid the section on these
  devices, which left them no way to download a lake.)
- Lake pack loading, failed or absent: the lakes section shows the existing
  pending, retry and "no lake data" messages. Offline with downloaded lakes,
  it lists those (`lakeScreenManifestProvider` already falls back to them).
- An unknown `country` or `region` in the address: the level above it.
- A window too short for a level's field and chips (a phone held sideways
  with the keyboard up, large text): the level keeps a least height, which
  grows with the diver's text size, and scrolls as a whole. A note in place
  of a list (loading, could not be loaded, nothing matches) scrolls when it
  is taller than its room. (Added in review.)

### New catalogue reads

The reads for browsing are in an interface of their own,
`SiteCatalogueBrowse`, beside `SiteCatalogue`, each by `CatalogueKind`:

- the countries of a kind with record counts;
- the regions of a country with counts, with the no-region count apart;
- the records of a country, or of one region, or of the no-region group,
  optionally narrowed by search words (see Search for what they match), by
  name. The whole list is read,
  with only the columns a row shows, and its rows are built as they scroll
  into view;
- the total count of a kind.

`SiteCatalogue.search` gains an optional kind, so each results group has
its own cap.

Like the existing reads they never throw; an unloaded catalogue answers as
empty.

(Changed while building: the first draft put these reads on `SiteCatalogue`
itself and read the records a page at a time.)

### Ways in

- **Sites list menu** (both copies in `site_list_content.dart`): "Import"
  becomes "Site catalogue" and is no longer hidden in a view-only browser.
- **Sites list empty state** and **site summary widget**: their Import
  buttons open the browser.
- **Sites list search row**: `Search built-in sites for "x"` becomes
  `Search the site catalogue for "x"` and opens `/sites/catalogue?q=x`. It is
  shown in demo mode and view-only mode too.
- **Dive sites map**: `LakeMapButton` is removed from the app bar, the phone
  corner controls and the wide control card, and the widget is deleted. The
  built-in layers menu gets one last row, "Site catalogue". Tapping a lake
  outline still opens that lake's map.
- **Settings > Data > Offline maps**: "Find lakes to download" opens
  `/sites/catalogue?section=lakes`.
- **Dive site 3D view**: the lake map link (`seascapeOpenLakeMap` in
  `SiteTerrainDock`) is removed. The lake map page no longer reads `?site=`:
  main dropped the page's site focus (#6223) while this was in review, since
  a site's own 3D view now draws the whole lake.

### Settings > Data > Offline maps

The lake section, where the build has the lake map (also on a device that
cannot draw it, whose downloaded lakes are updated and removed here),
becomes:

- heading "Lake maps" and the hint "Download a lake to view it without a
  connection.";
- the "Viewed lake tiles" row, unchanged;
- one row per lake that has an offline copy or an unfinished, stopped or
  outdated download, with the same controls as today, by name;
- a last row "Find lakes to download".

With nothing downloaded it is the tiles row and the last row.

This replaces the grouped, searchable list of every lake that #6208 put
there. `LakeOfflineCountryList` leaves Settings; its row
(`LakeOfflineTile`), its search (`searchLakeGroups`) and its country summary
move to the browser's lakes section. The two fold memories
(`lakeListOpenCountriesProvider`, `lakeOfflineOpenCountriesProvider`) go
with the folding lists, and so do strings that no longer have a user.

### Wording

| Key | Today | After |
| --- | --- | --- |
| `lakeMap_title` | 3D lake map | Lake map |
| `lakeMap_error_unsupported` | This device cannot draw the 3D lake map. | This device cannot draw the lake map. |
| `lakeMap_offline_section` | 3D lake map | Lake maps |
| `lakeMap_offline_hint` | Download a lake to view it in 3D without a connection. | Download a lake to view it without a connection. |
| `lakeMap_overlay_open` | {lake} in 3D | Lake map of {lake} |
| `lakeMap_action_open`, `lakeMap_lakes_title`, `lakeMap_action_openFull` | | removed with their widgets |

The same change in all 12 languages; the string descriptions lose "3D" too.
In German the lake map is the "Seenkarte", not the "Seekarte" that dropping
"3D" from "3D-Seekarte" leaves: a Seekarte is a nautical chart, and it is
what the app calls its nautical map style
(`test/l10n/german_lake_map_name_test.dart`). (Added in review.)
The `diveSites_import_*` strings that only the Import page used are removed.
New browser strings use a `siteCatalogue_` prefix. The 2D and 3D toggle on a
dive site's terrain view is a view mode, not a lake map label, and stays.

`docs/user/dive-sites.md` is rewritten for the browser, the new ways in and
the new names.

### Lake pack client

- `kLakePackManifestUrl` defaults to
  `https://github.com/submersion-app/submersion-bathymetry-pack/releases/latest/download/manifest.json`.
  `lake_pack_client_test.dart` pins the old address and changes with it.
- The supported `schemaVersion` set becomes `{0, 1}`. A sample manifest from
  the first dated release is kept as a test fixture, so a format change in
  the pack fails a test here.
- A dated release does not mark downloaded lakes as outdated: an offline
  copy's revision is the start of its archive's checksum, and the release
  tag is only stored beside it.
- This change is the last commit of the app pull request and is added only
  once a dated release exists and the new address has been fetched
  successfully. Until then the app keeps reading the `v0` manifest. No
  fallback code is added.

## The lake pack repository

The pack's side is a project of its own with its own design:
[Lake pack: real releases and builds that need no one's machine](2026-12-27-lake-pack-releases-and-ci-builds-design.md).
This feature needs one thing from it: the first dated release, which exists
after that design's pull requests A to C.

## Order of landing

1. The pack's pull requests A to C merge.
2. Eric starts the first dated release. Publishing is his to trigger.
3. The app pull request gets its last commit, the switch to
   `releases/latest`, once that release answers.

If the app pull request is otherwise ready before step 2, it can merge
without that commit, and the switch follows as a small pull request of its
own. Either way the app never points at an address that does not answer.

## Open pull requests this touches

All by alpheios-one; what happens to the open ones is Eric's call.

| PR | What it does | Effect of this design |
| --- | --- | --- |
| #6208 (merged 2026-12-27) | Groups the offline lake list by country, adds a search | Its list leaves Settings; its row, search and country summary are reused in the browser |
| #6216 | Overlay switches on the lake map; renames the site view's link "Whole lake in 3D" | Switches still useful. The link and its new name go |
| #6215 | One settings menu for every 3D terrain view | No conflict; it supplies the controls |
| #6210, #6211, #6213, #6217 | Other lake map work | Wording only: any "3D lake map" text needs the new name |

All of them edit the 12 translation files, so whichever merges later resolves
conflicts in `lib/l10n/arb/`, and drops "3D" from any lake map label it
adds.

## Calls made in this document, not decided by Eric

- Regions are shown only for a country with more than 50 records in the
  section.
- Search result groups are capped at 50.
- Rows carry no add button.
- Browse lists hide no record near a hand-made site, and mark "In my sites"
  by link only.
- The switch to `releases/latest` is held back until a dated release exists,
  in place of fallback code in the client.
- The Import page's quick-search chips (Caribbean, Red Sea and so on) and its
  "My Sites" results group are dropped; browsing and the "In my sites" mark
  replace them.
- `lakeMap_overlay_open` becomes "Lake map of {lake}".
- The offline section's heading is "Lake maps" (plural).
- The lake map page's `?site=` parameter is gone, with #6223 on main.
- This is built on main as it is now, not on the six open lake pull
  requests, and no test fails on "3D" in a lake label: such a test could
  turn main red when a pull request that passed CI earlier merges.

## Left to the builder

- How the drill-down levels are pushed so back goes up one level and a deep
  link opens the right level.
- Whether the new catalogue reads need an index. Measure first: the table
  has about 21,000 rows. An index needs a local cache schema rung.
- How "N of your sites" per lake is computed and cached for a diver with
  thousands of sites.
- Which parts of `LakeOfflineSection` and the lake list are extracted for
  reuse, and the file layout under a browser folder.
- Whether `MapCornerControls.moreButton` keeps other users after the lake
  button goes (it does today: the credits button on two pickers).
- The wording of the translations, following the l10n conventions.
