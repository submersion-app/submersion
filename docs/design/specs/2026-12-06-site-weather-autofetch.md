# Fetch weather when a dive gets a located site

Issue: #5427

## Problem

Weather is fetched on its own only when a dive is created by hand
(`NewDiveAfterCreate`). The usual path is different: dives come from the dive
computer without a site, and the site is assigned later in the dive editor.
Nothing fetches weather on that path, so the weather fields stay empty unless
the diver presses "Fetch weather" on every dive or runs the bulk fetch.

## Behaviour

On saving an existing, logged (not planned) dive in the editor, when the save
moved the dive to a different site, or gave its site a location:

| Case | What happens |
|---|---|
| New site has no location | nothing |
| No site, or a site without location, before | fetch in the background, fill empty weather fields only |
| Another located site before, dive has no weather | same, fill empty fields only |
| Another located site before, dive has weather, the sitting did not touch the weather | ask before the write: replace with the weather at the new site, or keep |
| Same, but the sitting changed a weather field | no question, fill empty fields only: the diver has just curated the weather |

- **Replace** writes every value the archive returned over the stored one
  (wind speed and direction, cloud cover, precipitation, humidity, weather
  code), as the manual "Fetch weather" does after its confirmation. Air
  temperature and surface pressure stay filled-if-empty, as everywhere else:
  they are often the dive computer's own readings. The description is never
  touched (the provider has no prose). Source and fetch time are stamped.
- **Keep** leaves every value as it is and still fills the empty ones.
- A failed fetch (offline, API error) is logged and nothing else: the save has
  already gone through and must never read as failed.

## Where

- `saveSitting` (`dive_detail_page_editing.dart`) asks the question before the
  write, from `session.stored` and `session.working`, and hands the answer to
  `DiveSittingFollowUp.run` as `replaceWeather`.
- `DiveSittingFollowUp.run` starts the fetch after the commit, not waited for,
  next to the tide step, through a new injectable `diveWeatherFillProvider`
  (as `diveTideRecordProvider`), so tests stand in for the network.
- The decision rules live as pure functions in a new small file
  `dive_site_weather.dart`, next to the dialog, so they are tested on their own.
- Fill reuses `BulkConditionsService.run(diveIds: {id})`: it reads the dive as
  stored (the site and any location the sitting wrote are committed by then),
  skips planned dives and dives with no gap, and fills empty columns only.
- Replace adds `DiveRepository.replaceDiveConditions`, a targeted column update
  in one transaction with the sync marker, beside `fillDiveConditions`.
  `WeatherRepository.fetchAndSaveWeather` is not reused: it rewrites the whole
  dive with `updateDive` and writes nulls over values.

## Decisions

1. **Ask before the write, not after.** A dialog after the save would need the
   page to still be there and would show after the edit mode closed. Asked
   before, the answer travels with the save. Rejected: a snackbar action after
   the save (easy to miss, and "ask" was the explicit choice in the issue).
2. **Question only when the weather was not edited in the same sitting.**
   Rejected: always ask. A diver who types weather and switches the site in one
   sitting has decided; replacing it would undo their typing.
3. **Question only when the old site had a location.** Without one the stored
   weather cannot have come from a fetch for the old place, so it is the
   diver's own and only gaps are filled. This matches the issue's rule 1.
4. **A site that gains its location in the same sitting as the switch** (GPS
   suggestion) does not trigger the question, only the fill. Its location is
   a held write known only after the commit. Rare; documented, not handled.
5. **Bulk edit is out of scope.** Its save has an Undo that restores the
   snapshot; a fill landing after the edit would survive an undone site
   change. The selection already offers "Fetch conditions" for the same dives.
   Follow-up issue.
6. **Missing precipitation stays empty.** `WeatherMapper.mapPrecipitation`
   turns a missing amount with no weather code into `none`. Automatic filling
   makes that more frequent, so it now returns null in that one case. A
   weather code still decides as before (code 0 with no amount stays `none`).
7. **Other paths that set a site** (GPS site matching, agent writes, import)
   are out of scope; the import summary and the bulk fetch cover them.
8. **No snackbar for a successful fill.** The new-dive path fills silently,
   and the values appear on the card as soon as the write lands.
9. **A failed replace is reported, a failed fill is not.** Replace is what
   the diver asked for in the dialog, so "weather unavailable" is shown (the
   existing `diveLog_edit_fetchWeatherUnavailable` text) and the old values
   stay. A background fill nobody asked for fails silently, as the new-dive
   path does.
10. **Dismissing the dialog means Keep.** The save itself is never cancelled
    by the question.
11. **The dive is read again after the weather lands.** The fetch finishes
    after the page has shown the saved dive, and nothing else re-reads it, so
    the follow-up invalidates `diveProvider` for that dive once the write
    succeeded. Alternative rejected: awaiting the fetch inside the save, which
    would hold the save open for the length of a network call.

## Tests

- Pure rules: every row of the table above, planned dives, site unchanged,
  site located in the sitting.
- Follow-up: the provider is called with `replace` true/false only in the
  right cases, and a failure in it does not stop the other steps.
- `replaceDiveConditions`: overwrites with non-null values, keeps air
  temperature and pressure when set, stamps source and time, marks sync.
- `mapPrecipitation(null)` without a code returns null.
- Widget: saving a sitting that switches between located sites with weather
  shows the question; Keep and Replace reach the follow-up.
