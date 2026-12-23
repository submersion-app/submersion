# Site weather and forecast: design

Release: v1.8.9. Size: one card, one data source, one on-device cache table.

## Intent

A diver looking at a dive site wants to decide whether to plan a dive there in
the next few days. Today the app fetches weather only for the date of a logged
dive. Nothing shows present or future weather.

**Goals**

- Show current conditions at the site and a five-day forecast.
- Make days easy to compare on what decides a dive: wind and waves first, then
  rain and air temperature.
- Stay useful with no signal, by keeping the last forecast on the device.

**Not in this change**

- Rating days against a diver's own wind or wave limits (it could be added to
  this layout later).
- Weather on the site list, the map, trips or the dive planner; alerts and
  notifications; copying a forecast into a logged dive.

**What would make it a failure**

- Anything that reads as "safe to dive". The card shows figures only, with no
  verdict and no good or bad colours.
- An old forecast that looks fresh.

## Approaches

| Approach | Trade-off |
| --- | --- |
| **Day strip (picked)** | Fastest way to compare days; hourly detail is condensed into three parts of the day |
| Hourly timeline, like the Tide chart | Shows calm windows within a day; slower to compare days, cramped on a phone |
| Strip rated against the diver's limits | Needs new settings; "within limits" can be read as "safe" |

Picked by the maintainer: the day strip, for comparing the next few days.

Everything below the pick is a proposal by the author of this document.

## The card

```
Weather                                  Updated 17:15
Now  26 °C, clear    Wind 9 km/h NE, gusts 23
     Waves 0.7 m, 6 s    Sea 28 °C

 Today    [Tue]     Wed      Thu      Fri
 cloud    cloud     rain     rain     rain
 28/22    29/25     29/27    29/21    24/20
 14 km/h  19 km/h   28 km/h  31 km/h  35 km/h
 0.9 m    0.8 m     1.5 m    1.4 m    1.7 m

 Morning            Midday             Afternoon
 11 km/h SE, 0.7 m  16 km/h SE, 0.8 m  19 km/h SE, 0.8 m

Waves are an offshore estimate. Weather data by Open-Meteo.com
```

- **Now** is the forecast hour nearest the present time.
- **The strip** is five days. Each shows the sky, high and low air temperature,
  strongest wind and highest waves. The first day is selected; tapping another
  selects it.
- **The parts** of the selected day are morning (06:00 to 11:00), midday (11:00
  to 15:00) and afternoon (15:00 to 19:00), each with strongest wind and gust,
  wind direction, highest waves with their period, and chance of rain.
- **Wind, waves and sky in the strip cover 06:00 to 19:00**, so a windy night
  does not make a calm day look bad, and the strip agrees with its parts. Today
  counts only the hours still to come. From 19:00 the strip starts tomorrow.
- All times and days are the site's own, read on the same clock as Tides. The
  forecast is asked for in UTC: the time zone the service picks has no daylight
  saving time offshore, and it gives every hour the same offset, which is wrong
  for the days after a clock change.
- Units follow the active diver: temperature, wind (km/h or knots) and wave
  height (metres or feet).
- On a narrow screen or with large text, the strip scrolls sideways instead of
  squeezing its columns.

## Where it appears

- **Site Details:** a new `weather` section, placed just before Tide in the
  default order. It is on by default, including for divers with a saved order,
  and can be hidden, moved and folded like any other card.
- **Built-in catalogue sites:** before Tides, unless the diver has hidden the
  card on their own sites.
- A site without coordinates has no weather card.

Opening a site with the card showing contacts Open-Meteo, as the Ecosystem card
already contacts its own sources. Hiding the card, or leaving it folded in the
list layout, sends nothing. Nor does the card until the current diver's settings
are loaded, at startup and after a change of diver.

## Data

- **Weather:** Open-Meteo forecast API (`api.open-meteo.com`), hourly air
  temperature, wind speed, gusts, direction, weather code and chance of rain.
  By default the service answers for a point on land, where the wind is often
  weaker than on the water: of 270 daytime forecasts at 90 built-in sites, 42
  differed by more than 5 km/h that way. A site in the sea or on a Great Lake is
  therefore asked for over the water, without the service's correction for
  height, which is wrong there. Salt or brackish water says so by itself, unless
  the site is a lake, quarry, cenote or pool. For any other site the marine
  service's answer tells: a fresh-water site is asked for over the water when it
  shows waves, and one with no water type when the answer holds any figure. A
  mountain lake has none, and asked for over the water would get the nearest
  cell, which may be a mountainside. The first look at such a site shows the
  weather on land until the marine answer is in. The two are saved apart, and
  the one on land stands in while there is none over the water.
- **Sea:** Open-Meteo Marine API (`marine-api.open-meteo.com`), hourly wave
  height, wave period and sea surface temperature. Requested for every site,
  because the service also forecasts waves on the Great Lakes. It answers those
  without a sea temperature, and a cenote a few kilometres from the coast with
  the sea's waves and temperature, so a fresh-water site shows waves only when
  the answer holds no temperature. A site with no water type whose site type is
  inland (lake, quarry, river, spring, cenote or pool) counts as fresh water.
  On the shore of a Great Lake the service answers with the lake's waves, so a
  fresh-water site of any of those types but lake never shows waves.
  Other inland points return no waves, which leaves the wave and sea lines out.
  Near a coast they still return the nearest sea's temperature, so a site with
  no water type shows the sea temperature only where there are waves. A salt or
  brackish site always shows it, unless it is a lake, quarry, cenote or pool:
  cut off from the sea, those show neither waves nor its temperature.
- Six days are requested, so five remain once the strip starts tomorrow.
- The two are fetched and cached separately. If the sea request fails, the
  weather still shows, with a line saying waves are unavailable, unless the last
  answer had none for the site.
- Only the coordinates are sent, rounded to about 110 m as the reef lookups do.

## Cache and offline

A new table in the on-device cache database (not the logbook, not synced),
keyed by source and rounded position, holding the response and its fetch time.

| Saved forecast | What happens |
| --- | --- |
| Under 1 hour old | Shown, no request |
| Older | Shown at once while a new one is fetched, then replaced |
| Older, and the fetch fails | Still shown, with its fetch time and "Could not update" |
| None, or no days left in it | Loading, then "Forecast unavailable" with Retry if it fails |

"Updated" shows the older of the two fetch times, with the day once it is not
today. Requests give up after 15 seconds. Rows older than seven days are deleted
when a new one is written.

An open card is looked at again every ten minutes, and on return to the app when
the last look is at least that old, because timers stand still while a phone
sleeps. A forecast that could not be saved is kept in memory and used as a saved
one would be.

## Code

- `lib/features/weather/`: a forecast service, entities, a repository that owns
  the cache rules, a pure summariser (hours to now, days and parts), providers,
  and the card split into small widgets.
- `lib/core/database/local_cache_database.dart`: the table and its version step.
- `SiteDetailSectionId`, the site page and the catalogue page: the new card.
- Existing pieces reused: weather code labels, unit formatting, site card
  layout. The historical fetch for dives is untouched.
- All new text is translated in every supported language.
- `PRIVACY.md`, `docs/developer/play-production-access.md` and
  `docs/user/dive-sites.md` describe the new lookup and card.

## Testing

Written first, with a fake HTTP client and a fixed clock:

- Service: request contents, malformed or failed responses, timeout.
- Summariser: hours past, the 19:00 rollover, sites in other time zones, empty
  sea values, short responses.
- Repository: every row of the cache table above.
- Widgets: loading, full, no sea, sea failed, stale, unavailable and retry;
  metric and imperial; phone and desktop widths; large text.
- Site page and catalogue page: present, absent without coordinates, and no
  request while hidden or folded. A saved section order gains the card.

## Left to the builder

File names, icon choices, exact spacing within the UI conventions, and how the
cached response is encoded.
