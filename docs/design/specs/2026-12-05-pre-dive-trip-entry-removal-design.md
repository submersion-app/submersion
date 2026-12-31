# Remove the pre-dive checklist entry point from the trip page

## Intent

The trip detail page's Checklist tab shows a "Pre-dive checklist" button
above the trip's to-do list. It reads as part of the to-do list, and the trip
page is not where a diver goes to start a pre-dive check, so its presence is
confusing. Remove it.

The button was one of five entry points in the original pre-dive design
(`2026-07-16-pre-dive-checklist-design.md`, "Trips"). Its only effect was to
stamp `tripId` on the new session, and nothing in the app reads that column.

## Goals

- The trip Checklist tab shows trip to-dos only.
- Pre-dive checks are still started from the dashboard card, the add-dive
  sheet, a planned dive's detail page, and the Tools tile, unchanged.

## Non-goals

- No new trip-level view of pre-dive runs.
- No change to the `pre_dive_sessions.trip_id` column, its sync
  serialisation, the session entity or repository, or the agent-access
  writes. A run's trip stays reachable through its auto-linked dive's
  `tripId`. Dropping the column would need a migration rung and sync work
  for no visible gain.

## Approaches

| Option | Trade-off | Outcome |
| --- | --- | --- |
| A. Remove the button | Smallest change; trip page has no pre-dive presence | **Picked** |
| B. Replace with a "Pre-dive runs" section on Overview | Gives the trip link a reader, but adds a section and a query, and still puts a start action on a page divers open to read | Rejected |
| C. Move to the trip overflow menu | Separates it from the to-dos, but still on a page nobody visits to start a check | Rejected |

Picked A because the problem is the location itself, not how the button
looks.

## Changes

- `lib/features/trips/presentation/widgets/trip_detail_tabs.dart`: the
  Checklist tab renders `TripChecklistsPanel` alone (drop the
  `OutlinedButton` and the `pre_dive` import). `_ChecklistTab` stays as a
  thin scroll wrapper or is folded away, builder's call.
- Delete the now-unused `trips_detail_preDive_action` string from every ARB
  file, its generated localization getters, and its entry in
  `test/l10n/kept_english_values.dart`.
- `showStartSessionSheet` keeps its `tripId` parameter only if something
  else still passes it; with the trip page gone nothing does, so remove the
  parameter and its plumbing in `start_session_sheet.dart` and the matching
  test case. (Builder's call, stated here: removing it avoids a dead
  parameter that invites the button back.)
- Tests: the trip page test that asserts the button is offered flips to
  assert it is absent; the two unlock-test assertions on the button are
  removed or flipped.
- Original spec: add a one-line note under its "Trips" entry point that it
  was removed by this design.

## Left to the builder

- Whether `_ChecklistTab` survives as a wrapper.
- Test wording.
