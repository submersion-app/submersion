# Weather of a site's dives when its coordinates change

Issue: #6273. Builds on the conditions fetch (#4329) and the replace of a
dive's weather (#5427).

## Behaviour

After a stored site is saved from its page:

| Coordinates | What happens |
|---|---|
| Set for the first time | "N dives are missing conditions" with **Fetch conditions**, for dives with an empty weather field |
| Moved further than the matching level's outer radius | asks once whether to replace the weather that was fetched for the old position |
| Moved less, unchanged or removed | nothing |

Only logged dives of the active diver count, and only those without a GPS fix
of their own: the others have a place whatever the site says.

## Where

- `siteMoveWeather` decides, from the two positions and the distance.
- `DiveConditionsQueries.getSiteWeatherDives` lists the dives.
- `SiteWeatherService.replace` writes through `replaceDiveConditions`.
- `SiteMoveWeatherFollowUp` shows the offer or the question.
- `showConditionsRun` is the progress and summary part of
  `showFetchConditionsFlow`, shared by both.

## Decisions

1. **An offer, not an automatic fetch.** One site can have hundreds of dives,
   each day a request. The existing flow shows progress and can be cancelled.
2. **The outer radius of "Auto site matching" is what counts as far** (500 m,
   1,000 m, 2,000 m). Rejected: the inner radius, which would ask after a
   correction of 101 m; and a setting of its own.
3. **Only fetched weather is replaced.** A dive whose weather source is not
   Open-Meteo holds the diver's own values. Editing fetched weather turns the
   source to manual on the dive page, so a dive edited there is left alone as
   well. Bulk edit does not change the source: a wind set there on a fetched
   dive counts as fetched and goes with Replace.
4. **After the save, not before it.** The site is saved whatever the diver
   answers, and nothing in the question changes the site. #5427 asks before
   the save because its answer is part of that save.
5. **On the app's navigator.** The page may be gone by the time the write is
   done.
6. **A dive with no archive values keeps what it has**, as does one whose
   site, time or weather changed since the question.
7. **Not covered:** coordinates that arrive through sync, bulk edit, a merge
   of sites, or the site match review.
