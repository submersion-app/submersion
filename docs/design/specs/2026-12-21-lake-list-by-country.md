# Lake list grouped by country

Issue #6007, builds on the lake map PRs for #5327.

## Goal

The 3D lake map's lake list (`LakeListPage`) groups the pack's waters by
country. Countries and lakes are sorted by name. Each country folds under a
header like the equipment list's groups (#4184). Every country starts
folded; the countries the diver opens stay open across restarts.

## Design

- **Grouping** (`domain/services/lake_country_groups.dart`): a pure function
  groups `LakeWater`s by the country codes they carry and sorts the groups
  by their shown name, then the waters in each by name, both with
  `compareTextForSort`. The country name comes in through a function, so the
  grouping needs no localisation and is tested on its own.
- **Border lakes** (`LakeWater.countries`): a lake is in the group of every
  country it lies in. A water in the manifest may list them in an optional
  `countries`, such as `"country": "CH", "countries": ["CH", "DE", "AT"]`.
  Its own `country` always counts, whether the list repeats it or not; a
  list holding anything but two-letter upper-case codes makes the manifest
  malformed, like a bad `country` does.
- **Country names** (`presentation/lake_country_name.dart`): the CLDR name in
  the app's UI language (`cldrCountryDisplayNames`), else the English name
  from `isoCountryNames`, else the English CLDR name
  (`cldrEnglishCountryNames`), which also covers the territories the site
  field does not suggest (Greenland, the Faroe Islands), else the code itself.
- **Open countries** (`presentation/providers/lake_list_folds_provider.dart`):
  a notifier holding the set of open country codes, stored per device in
  SharedPreferences under `lake_list_open_countries`. Writes run one after
  another, like `LakeMapControlsNotifier`.
- **Page**: a header per country, drawn by the shared
  `CollapsibleGroupHeader`, with the country's flag (when the diver shows
  site flags and a flag exists for the code) and the lake count; the lakes
  of an open country below it. A lake row no longer repeats the country.

## Decisions

1. **Where the open countries are stored.** SharedPreferences, per device.
   Rejected: the diver settings table, where the equipment folds live. That
   needs a schema migration and sync for a feature behind a flag, and the
   lake map's other preferences (controls, offline lakes) are per device too.
2. **What is stored.** The open country codes, not the folded ones, because
   the default is folded: a country new in a later pack release then starts
   folded with nothing to write. Codes rather than names, so a language
   change or a renamed country keeps the state.
3. **Which language names a country.** The app's UI language. Rejected: the
   place-name language, which defaults to English and governs stored
   geocode results, so a German interface would show "Switzerland".
4. **Unknown or nameless codes.** The manifest validates two upper-case
   letters but not that the code is assigned. A code without a CLDR or
   English name shows as the code itself and sorts by it; nothing is
   dropped.
5. **One country only.** Still a group with a header, so the list looks the
   same whatever the pack holds; the diver opens it once and it stays open.
6. **No Expand all / Collapse all.** The list has a handful of countries;
   not asked for, left out.
7. **Stale codes.** A stored code whose country left the pack stays stored
   and does nothing; the set is a few short strings, no cap or cleanup.
8. **Border lakes.** Listed under each of their countries, and counted in
   each, so a German diver finds Bodensee under Germany. Rejected: a list of
   border lakes in the app, which every pack release would have to match.
   The field is optional, so the schema version stays. Until a pack release
   fills it in, a lake shows under its one `country`. A lake downloaded for
   offline use keeps the countries its release listed; its copy is not
   rewritten when only the countries change, which shows only while the
   device knows no published release.

## Stress test

- *A tap before the preferences load?* SharedPreferences is loaded before
  the app starts (`sharedPreferencesProvider`), so the notifier reads the
  stored set synchronously; there is no loading phase to race.
- *Quick taps writing out of order?* Writes are chained, the last tap wins.
- *A failed write?* The state on screen keeps the tap; the chain swallows
  the error so later writes still run.
- *Many lakes in one country, long names?* Rows are ordinary list tiles in
  a lazy `ListView.builder`; long names wrap like before.
- *Screen readers?* The shared header reports button, expanded state and
  heading; the flag is decoration and hidden from them.
