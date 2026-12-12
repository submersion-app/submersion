# Time of day as a dive query field

Issue: #5623

## Problem

A diver wants a rule that sets the Night dive type on every dusk or night dive,
on import and over the existing log, and wants an agent on the MCP server to
find those dives. Both read the query language (rules through their condition,
the MCP `query` tool through the same registry), and the query language has no
time of day: only `date`, `year`, `month`, `day` and `weekday`.

The app already buckets every dive by sunrise and sunset at its site
(`TimeOfDayClassifier`, issue #3340) for Insights > Time Patterns > Dives by
Time of Day, and that chart opens the dives behind a segment. The bucketing
lives in Dart only, so nothing that filters through SQL can reach it.

## Goal

One new dive field, `timeOfDay`, with the five values of the Time Patterns
chart (`dawn`, `morning`, `afternoon`, `dusk`, `night`), the same answer as the
chart for every dive. Through the registry it becomes available, with no
further code, to:

- the rule builder, so a rule `timeOfDay in [dusk, night]` adds the Night dive
  type, after an import or when run over the whole log;
- the MCP `query` tool and its query-language resource, which is generated
  from the registry;
- the dive search, as a typed query (`timeOfDay = night`), and saved searches.

## Design

### A SQL function, not a stored column

`dive_time_of_day(start_ms, exit_ms, latitude, longitude)` is registered with
the app's other SQL functions (`registerAppSqlFunctions`) and returns the
bucket's enum name, or NULL for a dive without a start. It calls
`TimeOfDayClassifier.classify`, the same code the chart runs, so the two
cannot disagree.

The field's SQL passes `diveStartMillisSql`, `diveExitMillisSql` (the chart's
own start and exit) and the site's coordinates read by correlated subquery.

### Wording

Field label "Time of day"; the values reuse the chart's labels (Dawn, Morning,
Afternoon, Dusk, Night), so the builder and the chart speak alike.

## Decisions

| Question | Chosen | Rejected | Why |
|---|---|---|---|
| Where the bucket is computed | SQL function calling the Dart classifier | Stored column on `dives` | A column needs a migration, a backfill, sync of a derived value, and upkeep whenever a site's coordinates, a dive's site or its times change; a stale value would make rules and the chart disagree. The function needs none of that, and the app already registers Dart functions for the same reason (`dive_ambient_bar`, tank configuration). |
| Approximate time zone in SQL (longitude / 15) | No | | Dive times are site wall clocks; without the site's real zone and daylight saving a dive near sunset lands in a different bucket than in the chart. |
| Values | The five chart buckets, enum names | A boolean "is night", or a minutes-after-sunset number | The chart is what the diver already sees; a rule picks `dusk` and `night` together. A free offset would be a new concept with no counterpart in the app. |
| Free-text words (`night`) in search | Unchanged | Map `night`, `dusk` to the field | `night` today finds the Night dive type by name; widening it would silently change what a saved search returns. The typed query covers the need. |
| Insights repository | Unchanged, keeps classifying in Dart | Switch it to the SQL function | It also counts dives without a location, which the function does not report; both call the same classifier, so there is nothing to unify. |
| Web worker size | Accept the time zone data in `drift_worker.js` | Keep the field native-only | The worker must register every function the main database uses, or a rule fails with "no such function" in the browser. The data is the same the app already ships. |
| Worker-safe imports | `site_time_zone.dart` takes `visibleForTesting` from `package:meta` | Leave `package:flutter/foundation` | The web worker is compiled without Flutter; `web_worker_import_graph_test` fails otherwise. |
| Ticks | Field lists `dive_sites` and the measured-runtime tables | Dives only | A site's new coordinates or a new profile change the bucket; a live list must re-run. |

## Edge cases

- Dive without a site, or a site without usable coordinates (or 0,0): fallback
  clock 06:00 and 18:00, as the chart.
- Polar day or night: fallback, as the chart.
- Dive running past midnight: next day's sunrise, as the chart.
- Draft without an exit: entry alone decides.
- Malformed values reaching the function (text in a REAL column): treated as
  missing, never throws, so one bad row cannot fail a statement.

## Tests

- SQL function: buckets agree with `TimeOfDayClassifier` for a placed and an
  unplaced dive, NULL start yields NULL, bad argument types do not throw.
- Query field: `timeOfDay = night` and `timeOfDay in [dusk, night]` select the
  right dives on an in-memory database; `timeOfDay is empty` matches nothing
  that has a date.
- Labels: field and value labels resolve.
- Worker import graph test stays green.
