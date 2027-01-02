# Weather of a site's dives when its coordinates change

Issue: #6273. Builds on the conditions fetch (#4329) and the replace of a
dive's weather (#5427).

## Behaviour

After a stored site is saved from its page:

| Coordinates | What happens |
|---|---|
| Set where there were none | "N dives are missing conditions" with **Fetch conditions**, for dives with an empty weather field and no GPS fix of their own |
| Moved further than the matching level's outer radius | asks once whether to replace the weather that was fetched for the old position |
| Moved less, unchanged or removed | nothing |

Only logged dives of the active diver count. A dive with a GPS fix of its own
has a place while the site has none, so the offer leaves it out. The question
includes it: once a site has coordinates, a fetch takes them before the fix.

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
3. **Only dives with fetched weather are replaced**: Open-Meteo as the source,
   or a time of fetching. A description the diver types turns the source to
   manual and leaves the fetched values and that time. Such a dive stays
   manual when it is replaced, since the read card shows the diver's words
   only then. The source is one value for the whole dive, and an edit of the
   wind or the sky leaves it, as does a fetch that fills the gaps beside
   values typed before, so values entered by hand beside fetched ones cannot
   be told apart. The question says that they are replaced too. Rejected: turning the
   source to manual on every edit, which changes how the read card describes
   the weather.
4. **After the save, not before it.** The site is saved whatever the diver
   answers, and nothing in the question changes the site. #5427 asks before
   the save because its answer is part of that save.
5. **On the app's navigator.** The page may be gone by the time the write is
   done.
6. **A dive with no archive values keeps what it has**, as does one whose
   site, time or weather changed since the question.
7. **Coordinates removed and set again** look like a site gaining some. A dive
   without a fix that holds fetched weather can only have it from an earlier
   position, so the question is asked for those first.
8. **What the run did not reach can be retried from its summary**: dives whose
   request failed, and after a cancel those it did not come to. They are
   counted apart from dives the archive has nothing for, where asking again
   does not help. Once the summary is closed they are not offered again:
   nothing stores which position a dive's weather is from.
9. **Not covered:** coordinates that arrive through sync, bulk edit, a merge
   of sites, or the site match review.
