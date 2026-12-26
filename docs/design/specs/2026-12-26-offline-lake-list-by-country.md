# Offline lake list by country, with a search

Follows the lake list by country (#6007). Refs #5327.

## Goal

The Offline Maps page's lake section lists the pack's lakes, about two
thousand, in one flat list. It groups them by country like the 3D lake list
and gets the search that #6007 left out.

## Design

- **Grouping**: `groupLakesByCountry` and `CollapsibleGroupHeader`, as in the
  3D list. Border lakes are in the group of each of their countries.
- **Search** (`searchLakeGroups`): a pure function over the groups. A country
  whose name matches keeps all its lakes, else the lakes whose own name
  matches stay. Case and accents are ignored (`normalize`).
- **Open countries**: `lakeOfflineOpenCountriesProvider`, the 3D list's
  notifier under its own SharedPreferences key.
- **Offline count**: a folded country says how many of its lakes are kept on
  the device, and how many downloads are running or were stopped: a partial
  file takes up space too.
- **Files**: `lake_offline_section.dart` keeps the heading and the viewing
  cache, `lake_offline_country_list.dart` has the search and the groups,
  `lake_offline_tile.dart` the row of one lake.

## Decisions

1. **Own open countries.** Rejected: sharing the 3D list's. Opening a country
   to download from it would open it in the other list too.
2. **A search opens what it finds.** Its results are all unfolded, and folding
   one lasts until the search changes. Nothing is stored, so clearing the
   search brings back the list as it was.
3. **Still a sliver.** Only the rows on screen are built, and the groups are
   kept between keystrokes so the pack is sorted once.
