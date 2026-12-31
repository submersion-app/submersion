# Equipment filter: service due within N days (issue #1713)

## Intent

A diver wants the equipment list narrowed to gear that needs service within a
number of days they choose. Without it, gear due in 2 days is easy to miss, and
the only workaround is to sort by service date and do the date arithmetic by
eye. Issue #2259 added fixed Overdue and Due soon filters; Due soon uses the
reminder window from Settings (30 days by default). What remains is letting the
diver pick the window in the filter itself.

## Goals

- A new "Due within" choice on the filter sheet's Status row, with a days value
  the diver picks.
- The list it produces: every item that is overdue for service, plus every item
  with a date-based service clock due within N days.
- A saved filter keeps the window relative: "14 days" saved today still means
  the next 14 days when opened next month.
- Typed queries can use the same condition.

## Non-goals

- Changing Service due, Overdue or Due soon. The home strip's counted chips land
  on those, and their row counts must keep matching.
- Projecting dive- or hour-based clocks onto the calendar. They have no date.
- Changing the reminder settings or the dueSoon severity rule.

## Anti-goals

- An item with a dated clock inside the window that the filter misses because a
  worse dive or hour clock hides it.
- A saved filter that silently freezes to a calendar date.

## Decisions (made with Eric)

1. **What the list holds (option A):** overdue items (by any clock: date, dives,
   hours) plus items whose soonest dated clock is due in at most N days. Dive and
   hour clocks contribute only once overdue.
2. **Layout 1:** a separate "Due within..." choice chip in the Status row, after
   Due soon. Selecting it shows a "Due within" block under the row with preset
   chips (7, 14, 30, 90 days) and a number field for any other value, plus a line
   saying what the list holds. The active-filter chip on the list reads
   "Due within 14 days".
3. **Approach 1:** a new number query field, computed at query time from the
   current clock, so saved filters stay relative.
4. **Explore moves to the new field:** its "due in the next N days" gives the
   same answer as the chip; `nextServiceDue` is left as it is.

## Approaches considered

1. **New query field computed at query time (chosen).** A number field
   `serviceDueInDays`: whole days from now until the item's soonest dated clock,
   worked out in SQL from the cache and the current time. The chip lowers to
   `serviceDue = overdue OR serviceDueInDays <= N`. Saved filters stay relative;
   typed queries and Explore can use it.
2. **Reuse `nextServiceDue`.** Lower to `nextServiceDue <= today + N`. No new
   field, but Save stores a fixed date, so a saved window freezes.
3. **Filter in the list provider.** Breaks the rule that `EquipmentFilterQuery`
   is the only evaluator of a filter state (its census test), and saved filters,
   typed queries and the shared count logic would not see it.

## Design

### Cache: soonest due date

`equipment_service_status` (a local cache, no hlc, never synced) holds each
active item's worst severity and the worst clock's date. The worst clock is
chosen by severity first, then date, so a dive clock near its limit (dueSoon, no
date) hides a dated clock due in 45 days.

- Add a nullable integer column `soonest_due_date` (epoch ms): the earliest
  `dueDate` across all of the item's evaluated clocks, null when none has a date.
- Schema bump with a rung that adds the column (rungs live in
  `lib/core/database/migrations/ladder/`, the table in
  `lib/core/database/tables/equipment_service_status_tables.dart`). No backfill:
  the cache is rewritten from the engine.
- `equipmentServiceStatusCacheProvider` writes it, and the repository's
  `replaceAll` change check must compare it too; otherwise rows written before
  the upgrade never gain the value until something else about them changes.

### Query field

In `equipment_query_entity.dart`, a `FieldType.number` field
`serviceDueInDays` reading the cache:

- SQL: whole days from now to `soonest_due_date`, truncating toward zero to match
  `ServiceClockStatus.daysUntilDue` (`Duration.inDays`), and the engine's dueSoon
  test (`dueDate.difference(now).inDays <= window`). Now comes from SQLite
  (`strftime`), so the value is computed when the query runs. Builder's call
  (not Eric's): "within N days" counts whole 24-hour periods from now, the
  engine's rule, not local calendar days, so the chip, the dueSoon severity
  and the row badges agree, and the SQL needs no local timezone.
- Null (and `emptySql` true) when the item has no cache row or no dated clock.
- Same `tables: [serviceStatusTable]` as `serviceDue`, so the query-caches keeper
  and `awaitQueryCachesIfRead` refresh the cache before it is read.
- A label key and English label ("Service due in (days)"), plus translations.

### Filter state

- `ServiceDueFilter` gains a value for the windowed choice, and
  `EquipmentFilterState` gains the window in days (an int, required by that
  value, ignored otherwise, included in equality, hash, `toString` and
  `copyWith`; clearing the status axis clears it).
- Every existing `filter.serviceDue != null` path then treats it as a
  service-due view: factory-kit statuses (#2628), the count total, and
  invalidating clock evaluation on refresh. Any place that rebuilds a state
  from a subset of its fields must carry the window too, for example
  `equipmentStatusViewHasItemsProvider` in `equipment_query_providers.dart`,
  which copies only `serviceDue`.
- `EquipmentFilterQuery` lowers it to
  `OR(serviceDue = overdue, serviceDueInDays <= N)`.
- The `ServiceDueFilter` display extension gains names, the empty-state text
  ("No equipment due for service within 14 days") and subtitle ("Nothing is
  overdue or due in the next 14 days."), all plural-aware for N.

### Filter sheet

- "Due within..." chip after Due soon. Selecting it sets the window to the last
  value used in this sheet, else 30.
- The Due within block shows only while the chip is selected: preset chips
  7, 14, 30, 90 days and a whole-number field (1 to 3650, Explore's range). An invalid entry shows
  an inline error and restores the window the diver had when the edit began,
  not the last valid value: typed one key at a time, 4000 passes through a
  valid 400, which must not stick (found in the whole-branch review). Leaving
  the field with invalid text puts that window's number back.
- Units are days, not affected by the diver's unit settings.

### Explore (decided with Eric: one meaning everywhere)

Explore's `serviceDueWithin` field already answers "due for service in the
next 30 days", but it lowers to `nextServiceDue <= today + N`: the worst
clock's date, a fixed date in saved results, and no overdue arm. It moves to
the new field:

- `_days` in `explore_clause_lowering.dart` lowers a `serviceDueWithin` clause
  to the chip's condition, `OR(serviceDue = overdue, serviceDueInDays <= N)`,
  keeping its existing op handling (lt N means at most N - 1 days) and range
  check (0 to 3650).
- The field's path in `explore_subject_fields.dart` points at
  `serviceDueInDays`; the field description in the NL prompt
  (`nl_engine.dart`) says overdue gear is included. The worked example's
  clause text ("due for service in the next 30 days") is the model's own
  chip text and stays as it is.
- `nextServiceDue` itself is unchanged: it stays the worst clock's date for
  typed date queries.

### What does not change

- The home strip chips, the dashboard gear panel and the equipment summary
  widget keep using any, overdue and dueSoon.
- The `serviceDueEquipmentProvider` family does not offer the window; it serves
  those fixed severities.

## Edge cases

- **Few items:** no gear has clocks: the empty state explains the window.
- **Many items:** 15,000 dives and hundreds of items: the field is a correlated
  subquery on a primary-keyed cache, the same cost as `serviceDue`.
- **Item overdue on dives with a dated clock in 3 days:** listed (overdue).
- **Dated clock due today or exactly N days out:** listed (at most N days).
- **Shared gear and other divers:** the cache holds the active diver's verdicts;
  switching diver rewrites it, as for `serviceDue`.

## Left to the builder

- The enum value name, the state field name, and the widget keys.
- How the number field and presets share state in the sheet.
- Whether the agent-access column notes and query docs need regenerating for
  the new column and field.
