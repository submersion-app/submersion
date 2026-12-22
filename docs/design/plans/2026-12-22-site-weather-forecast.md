# Site weather and forecast Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Weather card on Site Details and catalogue site pages with current
conditions and a five-day strip, for deciding whether to plan a dive.

**Architecture:** `ForecastService` fetches raw Open-Meteo bodies;
`SiteForecastRepository` applies the cache rules and streams snapshots; a pure
`summarizeForecast` turns hours into now, days and parts; `SiteWeatherSection`
draws them. The cache is one new table in the on-device `LocalCacheDatabase`.

**Tech Stack:** Flutter, Riverpod, Drift, `package:http`, `package:clock`.

**Spec:** `docs/design/specs/2026-12-22-site-weather-forecast-design.md`.
**Issue:** 6022.

## Global Constraints

- Five days shown, six requested; daytime is 06:00 to 19:00 at the site; parts
  are 06 to 11, 11 to 15, 15 to 19; the strip starts tomorrow from 19:00.
- Fresh for 1 hour; requests give up after 15 seconds; rows older than 7 days
  are deleted on write.
- Figures only: no verdict, no good or bad colours.
- Only coordinates are sent, quantized with `ReefCoordinateKey`.
- Units through `unitFormatterProvider`: `formatTemperature`,
  `formatWindSpeed`, `formatDepth` (wave height, 1 decimal).
- Site wall-clock times are `DateTime.utc` built from the site's own fields.
- "Now" comes from `clock.now()`; tests set it with `withClock`.
- `Spacing` and `Radii` tokens in new widgets; no colour literals.
- New text in all 12 ARB files, then `flutter gen-l10n`.
- Never run a test folder; run the named files only.

## Review Focus

- A captive portal answers 200 with an HTML page: treated as a failed fetch, a
  saved forecast is not overwritten (Task 3).
- The page stays open past an hour or past 19:00: the card refreshes itself and
  "Today" is right (Task 4).
- Switching site in the desktop pane while Wednesday is selected: the new site
  opens on its first day (Task 5).
- A saved forecast from three days ago with no signal: only the days still
  ahead show, and the first is labelled by its real date (Tasks 2 and 5).
- Null values in the middle of an hourly array: skipped, never shown as 0
  (Tasks 1 and 2).

## Files

| File | Responsibility |
| --- | --- |
| `lib/core/database/local_cache_site_forecast_table.dart` | Table and its open-backstop SQL |
| `lib/features/weather/domain/entities/forecast_series.dart` | Hourly weather and sea values |
| `lib/features/weather/domain/entities/site_forecast.dart` | Now, day, part |
| `lib/features/weather/domain/services/forecast_summary.dart` | Hours to `SiteForecast` |
| `lib/features/weather/data/services/forecast_parser.dart` | Response body to series |
| `lib/features/weather/data/services/forecast_service.dart` | The two requests |
| `lib/features/weather/data/repositories/forecast_cache_dao.dart` | Cache rows |
| `lib/features/weather/data/repositories/site_forecast_repository.dart` | Cache rules |
| `lib/features/weather/presentation/providers/site_forecast_providers.dart` | Providers |
| `lib/features/weather/presentation/widgets/site_weather/` | The card |

---

### Task 1: Hourly series and parser

**Files:** create `forecast_series.dart`, `forecast_parser.dart`; test
`test/features/weather/data/services/forecast_parser_test.dart`.

**Interfaces, produces:**

```dart
class WeatherHour extends Equatable {
  final DateTime time;          // site wall clock
  final double? airTemp;        // celsius
  final double? windSpeed;      // m/s
  final double? windGust;       // m/s
  final double? windDirection;  // degrees it blows from
  final int? weatherCode;       // WMO
  final double? rainChance;     // 0-100
}
class SeaHour extends Equatable {
  final DateTime time;
  final double? waveHeight;     // metres
  final double? wavePeriod;     // seconds
  final double? waterTemp;      // celsius
  bool get isEmpty;             // all three null
}
class ForecastSeries<T> extends Equatable {
  final Duration utcOffset;
  final List<T> hours;
}
ForecastSeries<WeatherHour>? parseWeatherSeries(String body);
ForecastSeries<SeaHour>? parseSeaSeries(String body); // drops isEmpty hours
```

- [ ] **Step 1: Failing tests**
  - `reads hours, units and offset`: two-hour body with
    `utc_offset_seconds: -18000` gives offset `Duration(hours: -5)` and first
    time `DateTime.utc(2026, 12, 21, 17)`.
  - `a null inside an array stays null` and does not shift its neighbours.
  - `an array shorter than time reads as null past its end`.
  - `not JSON, an HTML page, a JSON list, a missing hourly block and an error
    body each give null`.
  - `an inland sea body gives a series with no hours`.
- [ ] **Step 2:** `flutter test test/features/weather/data/services/forecast_parser_test.dart`, expect compile failure.
- [ ] **Step 3:** Implement. Parsers catch every error and return null. A weather
  body with no hours is null; a sea body with no usable hours is an empty series.
- [ ] **Step 4:** Same command, expect PASS.
- [ ] **Step 5:** Commit `feat(weather): read Open-Meteo forecast and marine responses`.

### Task 2: Summary

**Files:** create `site_forecast.dart`, `forecast_summary.dart`; test
`test/features/weather/domain/services/forecast_summary_test.dart`.

**Interfaces, produces:**

```dart
enum DayPart { morning(6, 11), midday(11, 15), afternoon(15, 19); }
class ForecastPart {
  final DayPart part;
  final double? windSpeed, windGust;   // highest in the part
  final double? windDirection;         // of the windiest hour
  final double? waveHeight, wavePeriod; // highest wave and that hour's period
  final double? rainChance;            // highest
}
class ForecastDay {
  final DateTime date;                 // site date, midnight UTC-flagged
  final int? weatherCode;              // highest code in daytime
  final double? high, low;             // all hours of the date
  final double? windSpeed, waveHeight; // highest in daytime
  final List<ForecastPart> parts;      // parts still ahead only
}
class SiteForecast {
  final DateTime siteNow;              // site wall clock
  final WeatherHour? now;              // null when no hour is within 1 hour
  final SeaHour? seaNow;
  final List<ForecastDay> days;        // at most kForecastDays
}
const kForecastDays = 5;
SiteForecast summarizeForecast({
  required ForecastSeries<WeatherHour> weather,
  ForecastSeries<SeaHour>? sea,
  required DateTime now,               // an instant
});
```

An hour counts while it has not ended: the 14:00 hour still counts at 14:40.

- [ ] **Step 1: Failing tests** (helper builds six days of hours with a value per hour)
  - `five days from today, parts split at 11 and 15`.
  - `a windy night does not raise the day's wind`: 20 m/s at 02:00 and 22:00,
    5 m/s by day, gives 5.
  - `today counts only the hours ahead`: 15 m/s at 08:00, now 14:40, 6 m/s
    after: gives 6, with parts midday and afternoon.
  - `at 18:59 the strip starts today, at 19:00 tomorrow, five days both times`.
  - `the site's day is used, not the device's`: instant 2026-12-21 23:30 UTC at
    offset +10 gives first date 2026-12-22.
  - `an old series keeps only the days ahead`: read three days later gives
    three days and `now` from its own hour.
  - `a series wholly in the past has no days and no now`.
  - `nulls are skipped, and a day of nulls gives null, not 0`.
  - `no sea series leaves every wave null`.
  - `direction and period come from the hour that set the maximum`.
- [ ] **Step 2:** Run the file, expect compile failure.
- [ ] **Step 3:** Implement as pure functions.
- [ ] **Step 4:** Run the file, expect PASS.
- [ ] **Step 5:** Commit `feat(weather): summarise a forecast into days and parts`.

### Task 3: Service, cache table and repository

**Files:** create the table file, `forecast_service.dart`,
`forecast_cache_dao.dart`, `site_forecast_repository.dart`; modify
`lib/core/database/local_cache_database.dart` (table list, `schemaVersion` 30,
`from < 30` step, backstop). Tests:
`test/core/database/local_cache_migration_v30_site_forecast_test.dart`,
`test/features/weather/data/services/forecast_service_test.dart`,
`test/features/weather/data/repositories/site_forecast_repository_test.dart`.

**Interfaces, consumes:** the Task 1 parsers. **Produces:**

```dart
class SiteForecastCache extends Table  // 'site_forecast_cache'
  // source TEXT, coord_key TEXT, body TEXT, fetched_at INTEGER (epoch ms)
  // primary key {source, coord_key}
enum ForecastSource { weather, sea }
class ForecastService {
  ForecastService({required http.Client client});
  Future<String?> fetch(ForecastSource source, GeoPoint point); // null on failure
}
class ForecastReading<T> {
  final ForecastSeries<T> series;
  final DateTime fetchedAt;            // UTC instant
}
class SiteForecastSnapshot {
  final ForecastReading<WeatherHour>? weather;
  final ForecastReading<SeaHour>? sea;
  final bool refreshing;
  final bool weatherFailed, seaFailed; // the last fetch of each failed
}
class SiteForecastRepository {
  SiteForecastRepository({required ForecastCacheDao cache, required ForecastService service});
  Stream<SiteForecastSnapshot> watch(GeoPoint location, {required bool includeSea});
}
```

- [ ] **Step 1: Failing tests**
  - Migration, as `local_cache_migration_v28_kept_failures_test.dart`: fresh,
    from 29, and stamped 30 without the table.
  - Service: hosts `api.open-meteo.com/v1/forecast` and
    `marine-api.open-meteo.com/v1/marine`; `forecast_days=6`, `timezone=auto`,
    `wind_speed_unit=ms`; hourly
    `temperature_2m,wind_speed_10m,wind_gusts_10m,wind_direction_10m,weather_code,precipitation_probability`
    and `wave_height,wave_period,sea_surface_temperature`; coordinates to three
    decimals. A 500, a thrown error and a request silent for 15 seconds each
    give null.
  - Repository: `nothing saved` emits refreshing, then the forecast;
    `59 minutes old` sends nothing; `61 minutes old` emits the saved one as
    refreshing, then the new one; `old and the fetch fails` ends on the saved
    one with `weatherFailed`; `nothing saved and the fetch fails` ends with
    null weather and `weatherFailed`; `includeSea: false` never asks the marine
    host; `sea fails alone` keeps weather and sets `seaFailed`; `an HTML 200`
    counts as a failure and leaves the saved row alone; `an unreadable saved
    row` is refetched; `an inland sea answer` is cached, not a failure; `a fetch
    time in the future` counts as old; `a row 8 days old at another place` is
    deleted on write; `a cache that throws` still returns the fetched forecast.
- [ ] **Step 2:** Run the three files, expect compile failure.
- [ ] **Step 3:** Implement; weather and sea are fetched together. Regenerate with
  `dart run build_runner build --delete-conflicting-outputs`, never filtered.
- [ ] **Step 4:** Run the three files, expect PASS.
- [ ] **Step 5:** Commit `feat(weather): fetch and keep site forecasts on the device`.

### Task 4: Providers

**Files:** create `site_forecast_providers.dart`; test
`test/features/weather/presentation/providers/site_forecast_providers_test.dart`.

**Interfaces, produces:**

```dart
final siteForecastRepositoryProvider = Provider<SiteForecastRepository>(...);
typedef SiteForecastRequest = ({GeoPoint location, bool includeSea});
final siteForecastProvider = StreamProvider.autoDispose
    .family<SiteForecastSnapshot, SiteForecastRequest>(...);
```

- [ ] **Step 1: Failing tests:** `asks again after an hour while watched` (fakeAsync,
  one weather request at 59 minutes, two at 71); `the timer goes with the last watcher`.
- [ ] **Step 2:** Run the file, expect compile failure.
- [ ] **Step 3:** Implement on `weatherHttpClientProvider` and
  `LocalCacheDatabaseService.instance.database`, with a ten-minute `Timer` that
  calls `ref.invalidateSelf()`, cancelled in `onDispose`. A one-hour timer
  would fire just before the saved forecast turns an hour old and skip to two
  hours; the repository still asks at most once an hour while it succeeds. Add the `no-tick`
  comment the reef providers carry.
- [ ] **Step 4:** Run the file, expect PASS.
- [ ] **Step 5:** Commit `feat(weather): provide site forecasts`.

### Task 5: The card

**Files:** create in `site_weather/`: `site_weather_section.dart` (shell, states,
footer), `forecast_now_row.dart`, `forecast_day_strip.dart`,
`forecast_day_parts.dart`, `weather_code_icon.dart`; modify the 12 ARB files.
Test: `test/features/weather/presentation/widgets/site_weather_section_test.dart`.

**Interfaces, produces:**
`SiteWeatherSection({required GeoPoint location, WaterType? waterType})`;
`IconData weatherCodeIcon(int? code)`.

English text (prefix `siteWeather_`): `title` Weather; `now` Now; `wind` Wind
{speed}; `windFrom` Wind {speed} {direction}; `gusts` Gusts {speed}; `waves`
Waves {height}; `wavesPeriod` Waves {height}, {seconds} s; `seaTemp` Sea
{temperature}; `rainChance` Rain {percent}%; `morning`, `midday`, `afternoon`;
`updated` Updated {time}; `couldNotUpdate` Could not update; `unavailable`
Forecast unavailable; `wavesUnavailable` Waves unavailable; `offshoreEstimate`
Waves are an offshore estimate.; `credit` Weather data by Open-Meteo.com;
`dir_n` to `dir_nw` as eight short directions. Reused: `tides_label_today`,
`common_action_retry`, `wmoCodeLabel`.

- [ ] **Step 1: Failing tests** (provider overridden with a snapshot stream)
  - `shows now, five days and the first day's parts`; `tapping a day shows its
    parts`; the selected day is exposed as selected to a screen reader.
  - `metric and imperial`: `19 km/h` and `0.8m`, then `10 kts` and `2.6ft`.
  - `no sea data leaves out waves, sea and the offshore note`; `sea failed`
    shows `Waves unavailable`.
  - `stale and failed` shows the day and time fetched and `Could not update`.
  - `three days left` shows three, the first by its weekday unless it is today.
  - `loading` shows progress; `unavailable` shows Retry, which asks again.
  - `another location opens on its first day`.
  - `no overflow` at 320 and 1200 wide, text scale 1 and 2, in German, with
    -20 °C and 35 m/s.
- [ ] **Step 2:** Run the file, expect compile failure.
- [ ] **Step 3:** Implement. Strip columns share the width, with a minimum width
  scaled by the text scaler, and scroll sideways below it. The selection resets
  when `location` changes. "Updated" is the device's local time of the older
  fetch, with the weekday when not today. The credit links to
  `https://open-meteo.com/`.
- [ ] **Step 4:** `flutter gen-l10n`, run the file, expect PASS.
- [ ] **Step 5:** Commit `feat(weather): draw the site weather card`.

### Task 6: On the pages

**Files:** modify `lib/core/constants/site_detail_sections.dart` (`weather`
before `tide`; icon `Icons.wb_sunny_outlined`; description "Current weather and
a five-day forecast"; default list), `site_detail_section_pairs.dart` (full
width), `site_detail_page.dart`, `site_detail_page_editing.dart`
(`kSiteCalculatedSections`), `catalogue_site_page.dart`, `PRIVACY.md`,
`docs/developer/play-production-access.md`, `docs/user/dive-sites.md`. Tests:
`test/core/constants/site_detail_sections_test.dart`,
`site_detail_page_section_config_test.dart`, `catalogue_site_page_test.dart`,
new `site_detail_page_weather_card_test.dart`.

- [ ] **Step 1: Failing tests:** a saved order without `weather` gains it, visible,
  just before `tide`; the site page shows the card with coordinates and not
  without; hidden, or folded in the list layout, the provider is never read;
  fresh water asks for no sea; the catalogue page shows it before Tides.
- [ ] **Step 2:** Run the four files, expect FAIL.
- [ ] **Step 3:** Wire both pages: card present when the site has coordinates,
  `includeSea` false for `WaterType.fresh`. Update the three documents.
- [ ] **Step 4:** Run the four files plus every test file that pins the section
  list or was changed, expect PASS; `dart format .`; `flutter analyze`, no
  issues.
- [ ] **Step 5:** Commit `feat(dive-sites): show weather and a forecast on site pages`.

### Screenshots

Before Task 5, and after Task 6: Site Details at phone and desktop width, light
and dark, plus the no-signal state, rendered from the real widgets in a
throwaway test that is never committed.
