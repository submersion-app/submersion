# Trips without dates

Issue: #5287. Release: v1.8.9.

## Intent

A diver wants to start a trip before it is booked: the dream destination,
the resort, the dive centre, site wishes and planned costs, with the dates
added once the booking is made. Today every trip has a start and an end
date, and a new trip is seeded with today to today + 7 days, so an
unbooked trip must carry made-up dates. Those dates are not harmless: they
catch dives, schedule reminders, appear on the dashboard and are written
into exports.

## Goals

- A trip can have no dates at all. Dates are added later in the editor.
- An undated trip keeps everything that does not need a date: name,
  location, resort, liveaboard name, trip type, notes, site wishes, costs,
  checklists, gear lists, documents, side-trip links, cover photo.
- Undated trips are listed in their own section at the top of the trip
  list, above Upcoming.
- Every feature that reads a trip's dates makes a deliberate choice for an
  undated trip (mostly: skip it or show "Dates not set").

## Non-goals

- Rough dates (a month, a year, "sometime in 2027"). Decided: no.
- A separate "trip idea" entity or wish list. An undated trip is a trip.
- Any change to dated trips.

## Anti-goals

- A placeholder date that any reader can mistake for a real one. The
  feature fails if an undated trip catches a dive, schedules a
  notification, appears as the dashboard's next trip, or exports a made-up
  date, even though "it works" in the list.

## Decisions (made with the maintainer)

1. **No dates at all**, both or neither: a trip has a start and an end, or
   it has neither. There is no trip with only one of them.
2. **No dives until dated.** An undated trip never matches a dive by date
   (download, import, the dive editor's suggested trip), does not appear in
   a dive's trip picker, and its Dives tab tells the diver to set dates
   first. Dates cannot be cleared from a trip that has dives.
3. **Own section at the top** of the trip list ("Not dated yet"), above
   Upcoming and Past, each row showing "Dates not set" where the date range
   goes.
4. **Approach A: truly nullable dates** (below).
5. **A new trip starts dated**, today to today + 7 as now, with "Clear
   dates" available. The create-time "dives in these dates" offer is
   unchanged; it does not run for a trip saved undated.
6. **Submersion's own UDDF round trip keeps a trip undated.** The full
   export writes a Submersion extension marker for a deliberately undated
   trip; the importer keeps such a trip undated. A foreign trip with no
   dates (Subsurface and the like) still takes its dates from its dives,
   its name, or the existing fallbacks, as today.
7. **Dives win.** If a trip ends up undated with dives anyway (a sync merge
   of "clear dates" on one device with "add dive" on another, an MCP dive
   write, a bulk assignment), a repair sets its dates to span its dives
   (first dive's day to last dive's day). The repair runs after a sync
   apply; dive writes already run the existing trip date stretch
   (`stretchTripsToCoverDives`, #3351), which now dates an undated trip
   from its dives, and undo puts it back to undated.
8. **Checklist offsets are kept.** A checklist item stores the template's
   due offset alongside its due date. Applied to an undated trip, items
   with an offset get no due date yet; when the trip gets dates, those
   items get their due date from the new start.

## Approaches considered

- **A. Nullable columns (chosen).** `trips.start_date` and
  `trips.end_date` become nullable; `Trip.startDate` and `Trip.endDate`
  become `DateTime?`. The compiler flags every Dart reader, so each gets a
  deliberate branch. Cost: a table-rebuild migration, a larger diff, and the
  sync compatibility floor rises, holding older peers until they update.
- **B. A `dates_set` flag over placeholder dates.** Small migration, older
  peers keep syncing, but nothing forces a reader to check the flag, and an
  older peer or a missed reader treats the placeholder as real: exactly the
  anti-goal. Rejected.
- **C. A separate trip-idea entity.** Duplicates the trip's planning
  features (costs, wishes, checklists) or needs a conversion step. Rejected.

## Design

### Data

- Schema rung v442 (`currentSchemaVersion` 441 to 442; main took 440 for #5543 and 441 for #5578): rebuild `trips`
  with `start_date` and `end_date` nullable, every other column, index,
  trigger and foreign key preserved exactly. Follow the existing
  create-copy-swap rung helpers in `lib/core/database/migrations/` and put
  the rung helper in its own part file (the ladder and helper files are near
  the 800-line guard). Existing rows are copied unchanged; no row becomes
  undated.
- Drift table: `IntColumn get startDate => integer().nullable()()`, same
  for `endDate`. Update `before_open` table backstops if they describe the
  trips table shape.
- Invariant both-or-neither is enforced in the domain (entity constructor
  assert plus repository write guard), not by a SQL CHECK (a CHECK would
  need its own rebuild to change later and would reject a half-synced row
  instead of repairing it). A row read with exactly one date (only possible
  from a corrupt or hand-edited database) is read as undated.
- Sync: the trips payload carries `start_date`/`end_date` as null. Raise
  `minimumCompatibleSchemaVersion` 433 to 442 with a doc paragraph in the
  style of the existing ones: a reader below 442 cannot hold a null trip
  date (its non-null column would reject the row or its mapper would
  throw). Peers below 442 are held until they update. Their own payloads
  still arrive here unchanged (they always carry dates).
- Same rung adds `trip_checklist_items.due_offset_days` (nullable int,
  days before the trip start, as the template stores it), filled for new
  applies. Existing rows stay null (no backfill: their due dates stand).
  The column is synced; the floor rise below covers it.
- Bump `SafetyReviewService.engineVersion` only if it reads trips (check;
  the memory cue about its literal pin applies if so).

### Domain

- `Trip.startDate`/`endDate`: `DateTime?`. Add `bool get hasDates`.
- Date-derived getters (`durationDays`, `isUpcoming`, `isInProgress`,
  `endsBefore`, and the rest) return a neutral value for an undated trip:
  `durationDays` null, `isInProgress` false, `endsBefore` false. List
  sectioning does not rely on these; it checks `hasDates` first.
- `copyWith` must be able to clear the dates (a sentinel or explicit
  `clearDates` flag, following whatever the entity already does for its
  other nullable fields).
- `TripDates` (the editor field value) becomes nullable: `TripDates?`.

### Editor

- Header card: when the trip has dates, Start and End tiles as today, plus
  a "Clear dates" action. When it has none, one tile "Dates: Not set" that
  opens the start picker; picking a start seeds the end as the editor does
  for a new trip today.
- "Clear dates" is refused when the trip has dives, with a line saying
  why (decision 2).
- Return flight is hidden while the trip has no dates (it is anchored to
  the end date).
- Trip type change (`tripTypePicked`) leaves undated trips undated.
- New trip: starts dated (decision 5).
- Setting dates on a trip fills the due dates of its checklist items that
  have an offset and no due date (decision 8). Clearing dates clears the
  due dates of items with an offset, so dating the trip again fills them
  from the new start; a due date set by hand has no offset and stays
  (decided in review: a template due date counted from a start the trip
  no longer has would show as overdue on a trip with no dates).

### Trip list

- Section "Not dated yet" first, then Upcoming, then Past. Inside it,
  ordered by name (case-insensitive), ties by creation time.
- Each row shows "Dates not set" in the date slot, in every list density
  (compact, dense). In the table view, which has no section headers,
  undated rows come first under a date sort and the date cells read `--`,
  as every empty table cell does (builder's call: the table adapter has no
  localisation, and `--` is its one empty value). Clicking a date column
  header sorts with the shared table rule, empty values last in either
  direction, as every table in the app does.
- No upcoming stripe or countdown banner on an undated row.
- Side trips: an undated side trip under a dated parent nests under its
  parent as today. A dated side trip of an undated parent nests under the
  parent in the "Not dated yet" section. Side-trip date containment checks
  (date stretch messages and the like) skip when either trip is undated.

### Trip detail

- Header shows "Dates not set" in place of the range.
- Dives tab: an empty state, "Set the trip's dates to add dives", with a
  button to the dates editor. No "add dives" or candidate-dive list.
- Itinerary tab: an empty state, "Set the trip's dates to plan its days".
  Existing itinerary rows (impossible today, possible after clearing dates
  on a trip without dives) are kept but not shown until dates return.
- Weather, the day map and anything per-day: hidden.
- Overview cards that are date-free (costs, site wishes, checklists, gear,
  vessel) work unchanged. Cylinder fill forecast and scrubber margin hide
  their date-derived parts.

### Readers outside the trips feature

Every reader of a trip's dates gets an explicit undated branch. Dart
readers are found by the compiler. Raw SQL readers are not, and each must
be checked by hand; SQL comparisons with NULL are false, which already
excludes undated trips from range matches, but ORDER BY, display and JSON
output need a decision.

| Reader | Undated behaviour |
| --- | --- |
| `findTripForDate` (`trip_reads.dart`), dive download, import, dive editor suggestion | Never matches (NULL range; add a test) |
| Dive trip picker | Undated trips not offered |
| Dashboard next-trip panel, gauges | Skipped |
| Notifications (`notification_scheduler.dart`) | No reminders; existing ones for a trip whose dates are cleared are cancelled |
| Flight window (`flight_window_providers.dart`) | Not a current trip |
| Equipment providers | Treated as no date |
| Checklist apply and due dates | Decision 8: offset kept, due date filled when dated |
| Site area anchors, species facts, weather service | Skipped |
| CSV export | Empty date cells |
| UDDF full export | Date elements omitted, Submersion undated marker written (decision 6) |
| UDDF full import, `uddf_entity_importer.dart` | Marked trip stays undated; unmarked foreign trip unchanged |
| PDF export | "Dates not set" |
| Import mappers (Diving Log, import wizard names) | Unchanged: imported trips always have dates |
| MCP agent access: trip records, documents, column notes | Dates returned as null; column notes say a trip may be undated |
| MCP agent writes (`trip_writes.dart`, `trip_rules.dart`, day and checklist writes) | Creating an undated trip is allowed; day writes refused on an undated trip with a clear message |
| Trip query language (`trip_query_entity.dart`) | Date filters never match an undated trip; sorting puts undated last |
| Global search, connections, course links, profile hides, document owner options | Display "Dates not set" or omit the date; ORDER BY puts undated last |

The builder runs a final grep for `start_date`/`end_date` and for
`startDate`/`endDate` on trip rows before calling the work done.

### Localisation

New strings (all locales via the existing l10n flow): section header "Not
dated yet", "Dates not set", "Clear dates", the refusal line for clearing
dates on a trip with dives, and the two empty states.

## Constraints

- No placeholder dates anywhere, in storage or in memory.
- Units, colours and spacing per `docs/developer/ui-conventions.md`.
- Works at both ends: a diver with one undated trip, and one with many
  undated trips mixed with hundreds of dated ones; phone and desktop width.

## Left to the builder

- Exact rung mechanics, file splits and helper names.
- Neutral return values for the remaining date getters.
- Wording of the strings above, within the CDS-style voice of the app.

## Calls made by the designer (check these)

- Both-or-neither enforced in Dart, not with a SQL CHECK.
- Undated section ordered by name, ties by creation time.
- Clearing dates clears the due dates of offset-bearing checklist items
  and keeps hand-set ones; dating fills offset-bearing items with no due
  date. (Changed in review from keeping every due date.)
- The dives-win repair spans first to last dive day, in the dive-time
  (wall-clock-as-UTC) frame used by `findTripForDate`. It reuses the trip
  date stretch, so it is stamped for sync like any stretch rather than a
  silent local rewrite.
- An undated trip's Overview uses the prepare layout (as a trip still
  ahead does), and its date-based photo scans are hidden; adding photos by
  hand still works.
- The dive trip picker hides undated trips; the gear passport's picker
  (packing for a trip) still offers them.
- Existing itinerary rows on a trip whose dates are cleared are kept and
  hidden, not deleted.
