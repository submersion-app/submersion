# Weather conditions: fog, haze, storm, thunderstorm (#5578)

## Intent

Diving Log records weather as one value, and four of its values (fog, haze,
storm, thunderstorm) have no home in Submersion, which splits weather into
cloud cover and precipitation. A diver moving a Diving Log logbook over
(Martin, Sidemount-Forum post #215) wants these kept in a form Submersion
understands, and any diver should be able to record them by hand.

Today nothing is lost: the Diving Log importer copies the raw Weather word
into `weatherDescription` verbatim. But the import fills no structured weather
at all (even "rain" or "sunny" leave cloud cover and precipitation empty), so
these dives fall out of weather filters and Insights, and there is no
structured way to say "fog" or "thunderstorm" on any dive.

## Goals

- A new multi-select weather field, **Conditions**, with exactly four values:
  Fog, Haze, Storm, Thunderstorm. A dive holds any combination, or none.
- Editable on the dive page editor and in bulk edit; shown on the dive detail.
- Available wherever cloud cover and precipitation already are: dive list
  column filters and columns, rules, Insights (surface weather group), table
  editor, CSV export and Submersion CSV import, UDDF export and import, Excel
  and PDF export, dive merge and consolidation, sync conflict catalogue,
  agent access (document, writes, SQL column notes).
- Open-Meteo fetches fill it from the WMO weather code.
- The Diving Log import maps every recognised weather word into cloud cover,
  precipitation or conditions.

## Non-goals

- Trip-day weather (`trip_day_weather`) keeps its own model unchanged.
- Other importers (Shearwater Cloud, MacDive, Subsurface, DiveMate) are not
  changed. DiveMate shares the Diving Log reader but `DivingLogDiveFields`
  returns early for it; that stays.
- No new values beyond the four. Names are stored as text, so adding one
  later needs no migration.

## Anti-goals

- An imported Diving Log word must never vanish: an unrecognised word (or a
  value with any unrecognised part) still lands verbatim in
  `weatherDescription`.
- The diver's own picks must not be overwritten by a weather fetch.

## Approaches considered

1. **JSON list column on `dives` (chosen).** One nullable text column
   `weather_conditions` holding a JSON array of enum names, for example
   `["fog","storm"]`; null means none. Follows the existing list-in-text
   columns (`handSetFields`, `removedCylinders`, `extraRegulatorIds`). Syncs,
   merges, exports and conflicts as one dive field on the dive's own hlc.
   Filters use SQLite `json_each`. No index, which is fine at 15,000 dives.
2. Child table `dive_weather_conditions`: relational and indexable, but needs
   the child-sync machinery (own hlc, delete handling, merge of rows) for four
   flags.
3. Four boolean columns: simplest SQL, but every future value is a migration
   and every layer handles four fields.

Eric chose 1, and chose multi-select over a single value.

## Decided design

### Model

- `enum WeatherCondition { fog, haze, storm, thunderstorm }` in
  `lib/core/constants/app_enums.dart`, next to `CloudCover` and
  `Precipitation`, with `displayName` like its neighbours and a
  `localizedName(l10n)` extension in `environment_enum_display.dart`.
- `Dive.weatherConditions`: a `Set<WeatherCondition>` (empty when none), in
  the constructor, `copyWith` and `props`.
- Column `weatherConditions` (`text().nullable()`) in
  `tables/dive_tables.dart`, right after `precipitation`.
- Codec: write null for an empty set, otherwise a JSON array of names in enum
  declaration order (stable output, so equal sets serialise equally and sync
  and conflict comparisons do not see spurious changes). Reading ignores
  unknown names (a newer app's value on an older one) and tolerates null,
  empty string and malformed JSON as empty. The codec lives in its own small
  file (for example `dive_log/data/weather_conditions_codec.dart`) and is the
  only place that reads or writes the JSON.
- Schema: new rung after `currentSchemaVersion` 437 (renumber if main moves),
  a backstop in the before-open child-column assertions, and the `_assert...`
  helper in its own part file under `migrations/helpers/` (see the dives
  column checklist: `dive_migrations.dart` and `before_open.dart` sit at the
  800-line guard). No data backfill: existing dives start with none, even
  those whose stored WMO code says fog or thunderstorm (Eric's decision; a
  re-fetch or hand edit fills them). So no data rung and no sync republish.

### Editing

- Dive page editor, environment card: a **Conditions** row under
  Precipitation with four `FilterChip`s (toggle on/off), styled per
  `docs/developer/ui-conventions.md`. The chips wrap on a phone.
- Picking or clearing a condition counts as a sky edit, like
  `weatherSkyEdited`: it drops a fetched `weatherCode` so the read card
  describes the diver's values rather than the forecast's. The weather source
  stays as it was.
- Bulk edit: a Conditions field that sets the whole list (replace, not add or
  remove), including setting it to none. It is a `BulkField` and therefore
  also a rule action.

### Display

- Dive detail, Weather area: a "Conditions" row showing the localized names
  joined with ", " in enum order. Hidden when empty. Counts toward the
  section gate (`dive_detail_section_gates.dart`) and the environment section
  "has data" check.
- `buildLocalizedWeatherDescription` gains the conditions as an input: when
  there is no stored description and no WMO code label, the generated line
  includes the condition names after cloud cover. When a WMO label is used
  (it already says Fog or Thunderstorm), conditions are not repeated.

### Filters, rules, Insights

- Planning found that cloud cover and precipitation are not filterable
  today (their dive list column headers offer only Hide, and the query
  language has no weather fields). Eric chose to make Conditions filterable
  anyway, the first weather field that is.
- A query field `weatherConditions` (enum values: the four names) on the
  dive entity. `weatherConditions = fog` matches a dive whose set holds fog
  (`EXISTS (SELECT 1 FROM json_each(weather_conditions) WHERE value = ?)`),
  `!=` is its negation over dives that have a set, `in (...)` matches any
  of the values, and `:none` / `:any` test for an empty set. This needs a
  set-membership option on `QueryField` that the compiler honours. Because
  the query language drives them, column filters, rule conditions and saved
  queries all get it.
- `DiveField.weatherConditions` for the dive list column. Its cell menu
  offers "with" and "without" for each condition the dive holds, like tags.
- Rules: the bulk-field action above, plus conditions through the query
  field.
- Insights surface weather group: a new `ConditionsCategoryCard` for
  Conditions after Precipitation. A dive counts once under each of its
  conditions, so the bars can total more than the dive count; the subtitle
  says so. Hidden when no dive in range has a condition, like its
  neighbours.

### Import and export

- Submersion CSV: a `weatherConditions` column written as names joined with
  `;`, read back the same way (unknown names ignored). Add it to the
  Submersion CSV signature so round trips stay recognised.
- Generic CSV import presets: not changed.
- UDDF export: one `<weathercondition>` element per value inside the
  existing weather block, alongside `cloudcover`. UDDF import reads them back.
- Excel and PDF (detailed template): a Conditions value next to
  precipitation.

### Open-Meteo

- `WeatherMapper` derives conditions from the WMO code: 45 or 48 gives Fog,
  95 to 99 gives Thunderstorm. `WeatherData` carries the derived set.
- The fetch never adds Haze or Storm, and never removes a value the diver
  picked. How it writes depends on the path:
  - **Fill-only paths** (bulk conditions service, draft conditions service,
    agent fill, fetch after save; `fillDiveConditions`): the derived
    conditions are added only when the same fill writes the WMO code. A dive
    whose sky the diver set by hand (code dropped) gets nothing. Adding a
    condition alone does not make a dive count as "filled" in
    `BulkConditionsResult`. (Builder's call, confirmed in design review.)
  - **Not a gap:** an empty conditions set never makes a dive a fetch
    candidate (`getDivesNeedingConditions`, `countDivesNeedingConditions`,
    `_hasGap`, `conditionsGapColumns` stay as they are).
  - **Replace paths** (editor re-fetch `applyFetchedWeather`, site move
    `replaceDiveConditions` / `dive_site_weather.dart`, agent `refetch: true`):
    swap the code-implied conditions. If the dive still stores the old WMO
    code, remove the conditions that old code implies, then add the ones the
    new code implies. A stored code means the diver has not edited conditions
    since that fetch (any hand edit to conditions drops the code, see
    Editing), so what it implies came from the forecast. If no code is
    stored, only add. Accepted edge: a diver who picked Fog before a fetch
    that also said fog loses it on a replace. Eric chose this over add-only
    (stale Fog from an old site) and over per-value provenance (model, sync
    and conflict cost).
  - Conditions join the replace path's compare-and-replace guard
    (`ReplacedWeather` / `replacedWeatherOf`), and a hand-set conditions set
    counts as edited weather in `hasReplaceableWeather` / `_weatherEdited`
    so a site move asks before replacing it.

### Diving Log import

`DivingLogDiveFields.apply` replaces the verbatim copy with a mapper
(`divinglog_weather_values.dart`, alongside `divinglog_place_values.dart`):

- Split the raw value on `,`, `/`, `;` and `+`, trim each part, and match
  case-insensitively against an English and German word table.
- Starting table (the builder may extend it with clear synonyms):
  - Cloud cover: sunny, clear, sonnig, klar, heiter → clear; partly cloudy,
    leicht bewölkt, teilweise bewölkt → partlyCloudy; cloudy, bewölkt →
    mostlyCloudy; overcast, bedeckt → overcast.
  - Precipitation: drizzle, Nieselregen → drizzle; light rain, leichter
    Regen → lightRain; rain, Regen → rain; heavy rain, starker Regen,
    Starkregen → heavyRain; snow, Schnee → snow; sleet, Schneeregen → sleet;
    hail, Hagel → hail.
  - Conditions: fog, foggy, Nebel, neblig → fog; haze, hazy, Dunst, dunstig,
    diesig → haze; storm, stormy, Sturm, stürmisch → storm; thunderstorm,
    Gewitter → thunderstorm.
- If two parts map to the same single-value field (for example "sunny,
  cloudy"), the first wins for that field.
- If every part is recognised, only the structured fields are filled and
  `weatherDescription` is left empty. If any part is unrecognised, the whole
  original text also goes to `weatherDescription`, exactly as today.
- The existing test that expects `weatherDescription == 'Regen'` changes to
  expect precipitation rain and no description.

## Left to the builder

- Exact l10n keys and wording in all ARB files (`enum_weatherCondition_*`,
  edit and detail labels, Insights title and subtitle, conflict field label,
  rules label, dive field label and short label).
- Whether the dive list column shows full names or short labels.
- Chip icons, if any.
- The precise UDDF element name, checked against how cloud cover is written.
- Every census list in the dives-column checklist (consolidation fill groups,
  mirrored or unmirrored fields, human or measured fields, agent write
  coverage, conflict catalogue, generated SQL column notes).
