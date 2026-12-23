# Return Flight on the Itinerary Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Set, change, clear and see the trip's return flight on the itinerary, and name the departure on the "Time left to dive" card.

**Architecture:** The itinerary edits the existing `Trip.returnFlightAt` through the trip page's sitting (`tripReturnFlightField`), so there is one value. A pure helper picks the one day that carries it. The day sheet and the trip header share one row widget.

**Tech Stack:** Flutter, Riverpod, the repo's `EditSession` / `SittingList` record editing.

**Spec:** [2026-12-23-return-flight-on-itinerary-design.md](../specs/2026-12-23-return-flight-on-itinerary-design.md)

## Global Constraints

- No new column, migration or l10n string. Reuse `trips_edit_label_returnFlight`, `trips_edit_returnFlightNotSet`, `trips_edit_returnFlightClear`, `flightWindow_departs`, `flightWindow_surfaceBy`.
- `returnFlightAt` is wall-clock-as-UTC: build it with `tripReturnFlightAt(date, time)` and never call `toLocal()` on it.
- Times go through `UnitFormatter.formatTime`, dates through `formatDate`.
- Spacing from `Spacing`, colours from `colorScheme`, type from `textTheme`.
- Run only the test files named here, by path.

## Review Focus

1. A small phone with the keyboard up: the taller sheet must scroll, not overflow (Task 3).
2. A flight the day after the trip ends: changing its time must not move its date (Task 3).
3. A trip whose dates were cleared in this sitting: no row offered, as in the header (Task 4).
4. Two rows for one date (sync can leave them): the flight shows on one of them, not both (Tasks 1 and 4).
5. An early flight such as 00:30: it belongs to its own calendar date in every time zone (Task 1).

---

### Task 1: Which day carries the flight

**Files:**
- Create: `lib/features/trips/domain/services/return_flight_day.dart`
- Test: `test/features/trips/domain/services/return_flight_day_test.dart`

**Interfaces:**
- Consumes: `tripDay(DateTime)` from `trip_dive_days.dart`.
- Produces: `bool isReturnFlightOn(DateTime? flight, DateTime date)` and `ItineraryDay? returnFlightDay(List<ItineraryDay> days, DateTime? flight)`.

- [ ] **Step 1: Write the failing tests** with rows for 6, 7 and 8 March 2026:

```dart
expect(returnFlightDay(days, null)!.id, 'd8');                          // none set: last
expect(returnFlightDay(days, DateTime.utc(2026, 3, 7, 14, 30))!.id, 'd7');
expect(returnFlightDay(days, DateTime.utc(2026, 3, 9, 10))!.id, 'd8');  // off the itinerary
expect(returnFlightDay(const [], DateTime.utc(2026, 3, 7)), isNull);
expect(returnFlightDay(days.reversed.toList(), null)!.id, 'd8');        // any order
expect(returnFlightDay([...days, twinOfD7], DateTime.utc(2026, 3, 7, 9))!.id, 'd7');
expect(isReturnFlightOn(DateTime.utc(2026, 3, 8, 0, 30), DateTime(2026, 3, 8)), isTrue);
expect(isReturnFlightOn(DateTime.utc(2026, 3, 8, 0, 30), DateTime(2026, 3, 7)), isFalse);
expect(isReturnFlightOn(null, DateTime(2026, 3, 7)), isFalse);
```

- [ ] **Step 2: Run** `flutter test test/features/trips/domain/services/return_flight_day_test.dart`. Expected: does not compile, functions undefined.
- [ ] **Step 3: Implement both functions.** The first row on the flight's date, else the latest-dated row.
- [ ] **Step 4: Run it again.** Expected: pass. Also run it with `TZ=Australia/Sydney`.
- [ ] **Step 5: Commit** `feat(trips): pick the itinerary day that carries the return flight`.

### Task 2: One Return Flight row for the header and the sheet

**Files:**
- Create: `lib/features/trips/presentation/widgets/return_flight_tile.dart`
- Modify: `lib/features/trips/presentation/editing/trip_header_card_editor.dart` (the `trip-edit-return-flight` ListTile)
- Test: `test/features/trips/presentation/widgets/return_flight_tile_test.dart`

**Interfaces:**
- Produces: `ReturnFlightTile({Key? key, required DateTime? flight, bool timeOnly = false, required VoidCallback onTap, required VoidCallback onClear})`, a `ConsumerWidget`.

- [ ] **Step 1: Write the failing tests:** no flight shows "Not set" and no clear button; `timeOnly: true` shows `2:30 PM` and not the date; `timeOnly: false` shows both; tapping the clear button calls only `onClear`, tapping the row calls only `onTap`.
- [ ] **Step 2: Run the file.** Expected: does not compile.
- [ ] **Step 3: Move the header's ListTile into the widget unchanged** (icon, strings, zero content padding), adding `timeOnly`. Use it in the header with the key `trip-edit-return-flight`.
- [ ] **Step 4: Run** the new file and `test/features/trips/presentation/editing/trip_header_card_editor_test.dart`. Expected: pass, header test unedited.
- [ ] **Step 5: Commit** `refactor(trips): share the Return Flight row`.

### Task 3: The row in the day sheet

**Files:**
- Modify: `lib/features/trips/presentation/widgets/itinerary_day_edit_sheet.dart`
- Test: `test/features/trips/presentation/widgets/itinerary_day_edit_sheet_test.dart` (new)

**Interfaces:**
- Consumes: `ReturnFlightTile`, `isReturnFlightOn`, `tripReturnFlightAt`.
- Produces: `showItineraryDayEditSheet` gains `DateTime? returnFlight` and `ValueChanged<DateTime?>? holdReturnFlight`. A null `holdReturnFlight` means this day does not offer the row.

- [ ] **Step 1: Write the failing tests.** Open the sheet for 8 March 2026 (row key `itinerary-return-flight`):
  - no `holdReturnFlight`: the row is absent;
  - no flight, tap, OK, Save: holds `DateTime.utc(2026, 3, 8, 12)`;
  - flight `DateTime.utc(2026, 3, 9, 10)`: the row shows date and time; tap, OK, Save still holds 9 March 10:00;
  - clear, Save: holds null;
  - set, then dismiss the sheet: `holdReturnFlight` never called;
  - 360 x 640 view with a 280 bottom inset: no exception, and Save can be scrolled to and tapped.
- [ ] **Step 2: Run the file.** Expected: does not compile.
- [ ] **Step 3: Implement.** The row sits under the day type. Tapping opens `showTimePicker` from the held flight, else 12:00; the result is `tripReturnFlightAt(heldFlight ?? day.date, picked)`. The sheet keeps the value in its state and calls `holdReturnFlight` in `_save`, after the planned-dives checks. Wrap the sheet's column in a `SingleChildScrollView`.
- [ ] **Step 4: Run** it and `test/features/trips/presentation/widgets/trip_itinerary_tab_test.dart`. Expected: pass.
- [ ] **Step 5: Commit** `feat(trips): set the return flight from an itinerary day`.

### Task 4: The day card's line, and the tab's wiring

**Files:**
- Modify: `lib/features/trips/presentation/widgets/itinerary/itinerary_day_card.dart`, `lib/features/trips/presentation/widgets/trip_itinerary_tab.dart`
- Test: `test/features/trips/presentation/widgets/trip_itinerary_flight_test.dart` (new, using `trip_itinerary_tab_harness.dart`)

**Interfaces:**
- Consumes: `returnFlightDay`, `isReturnFlightOn`, the sheet's two new parameters.
- Produces: `ItineraryDayCard` gains `DateTime? returnFlight` (null on every day but the one that carries it) and `ValueChanged<DateTime?>? holdReturnFlight`, passed to the sheet.

- [ ] **Step 1: Write the failing tests:**
  - locked tab, flight on a row's date: `Flight departs 2:30 PM` appears once;
  - two rows on that date: still once;
  - flight the day after the last row: no line on any card;
  - in a sitting, last day, set noon and Save: `session.valueOf(tripReturnFlightField)` is that day at 12:00 UTC;
  - in a sitting, a day that does not carry it: no `itinerary-return-flight` row;
  - in a sitting on a trip with no dates that still holds rows: no row on the last day;
  - 360 px wide at text scale 1.5: no overflow.
- [ ] **Step 2: Run the file.** Expected: fail.
- [ ] **Step 3: Implement.** The line follows the place line, in its style, with `Icons.flight_takeoff`; its text is `Expanded` so it wraps. The tab works out `returnFlightDay(days, trip.returnFlightAt)` once and passes `holdReturnFlight` only in a sitting, only to that day, and only when `trip.hasDates`.
- [ ] **Step 4: Run** it plus `itinerary/itinerary_day_card_test.dart` and `trip_itinerary_tab_day_cards_test.dart`. Expected: pass.
- [ ] **Step 5: Commit** `feat(trips): show the return flight on its itinerary day`.

### Task 5: The countdown names the flight

**Files:**
- Modify: `lib/features/safety/presentation/widgets/flight_window_card.dart`, `docs/user/trips.md`
- Test: `test/features/safety/presentation/widgets/flight_window_card_test.dart`

- [ ] **Step 1: Extend the open-state test:** `find.textContaining('Flight departs')` finds one widget, separate from the `Surface by` one. Add to the closed and conflict tests that it is found exactly once.
- [ ] **Step 2: Run the file.** Expected: the open test fails.
- [ ] **Step 3: Implement** a second `bodyMedium` line in the open state only. In `docs/user/trips.md`, say under Itinerary that the last day (or the flight's day) sets the return flight, and that it is the same one as in the trip's details.
- [ ] **Step 4: Run** it plus `test/features/safety/presentation/pages/no_fly_page_flight_card_test.dart`. Expected: pass. Then `dart format .`, `flutter analyze` and `python3.14 scripts/checks/check_docs_links.py`, all clean.
- [ ] **Step 5: Commit** `feat(safety): name the flight the dive countdown runs to`.
