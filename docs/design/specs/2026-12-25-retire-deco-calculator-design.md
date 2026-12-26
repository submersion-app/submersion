# Retire the Deco Calculator in favour of the Dive Planner

Issue: [#6135](https://github.com/submersion-app/submersion/issues/6135).
Release: v1.8.9.

## Intent

The Deco Calculator takes one depth, one bottom time and one gas. The dive it
works out is a subset of what the Dive Planner plans, and features keep being
asked for twice: CCR in the calculator (#6096, PR #6097) when the planner
already has CCR, and depths below 60 m (#1267) when the planner has no such
limit. Keeping two screens means building and maintaining the same thing twice.

The decision: remove the Deco Calculator. The Dive Planner is the one place to
work out a dive. Its existing Quick plan (one depth, one bottom time) is the
single-level start.

## Goals

- The Deco Calculator screen, its Planning hub card and its user guide section
  are gone.
- Every way into the calculator that a diver may have saved leads to the Dive
  Planner instead of an error or a dead slot.
- Nothing else in the app changes behaviour.

## Non-goals

- No live readout in the Quick plan dialog. NDL and stops appear after Create,
  as today. Divers lose this by choice; it can be added later if it is missed.
- No replacement for the calculator's tissue readouts or water presets. Its
  results showed GF99 with the leading compartment, the surface GF and a
  16-compartment tissue loading chart at the end of the bottom time. The
  planner shows the no-stop time, the ceiling, the stops and the time to
  surface, and none of those three. The calculator also had Standard (EN13319)
  and Brackish water presets; the planner offers salt, fresh or a custom
  salinity. This was missed when the design was approved, which then named the
  live readout as the only loss, and was found in the review of PR #6168.
- No change to Quick plan's range. It was 5 to 40 m, up to 120 minutes, when
  this was written; #6154 widened it to 5 to 150 m while this was in review.
- No in-app notice that the tool was removed. The release notes say so.

## Anti-goals

- A nav bar with an empty or broken slot where the "Deco" shortcut was.
- An old link that lands on an error page or silently on the dashboard.
- A redirect that discards a plan the diver has not saved.

## Approaches considered

1. **Merge with a live single-level start.** Remove the calculator and give the
   planner sliders that show NDL and ceiling as they move. Keeps the instant
   feedback, but the planner works from segments through the plan engine while
   the calculator recomputes from plain values, so this is new planner work
   built on a guess at demand.
2. **Simplify.** Keep the calculator as a deliberate quick-check tool, add a
   hand-off card to the planner, and send all new features to the planner.
   Keeps the feedback and is a small build, but two screens remain.
3. **Keep as is.** Both screens stay, with a note on which features belong
   where. The duplication continues.
4. **Plain removal (chosen).** Delete the calculator and point its entry points
   at the planner. Smallest lasting surface: one screen, no rule to police.
   Chosen by the maintainer over 2, with the loss of live feedback accepted.

Two variants of 4 were also declined: opening the Quick plan dialog
automatically for arrivals from old links (a navigation special case that only
matters for a while), and adding a live readout to the Quick plan dialog
(option 1 in a smaller form).

## What is removed

- `lib/features/deco_calculator/` (page, providers, info sheet, five widgets)
  and `test/features/deco_calculator/`.
- The Deco Calculator entry in `planningToolsOf`
  (`lib/features/planning/presentation/planning_tools.dart`) and its case in
  `PlanningPage._buildTool`.
- The `deco-calculator` entry in `kNavShortcuts` and in `kNavShortcutPages`.
- Text keys used only by the calculator, in all 12 languages, including
  `planning_card_decoCalculator_*`, `info_decoCalculator_*` and
  `navShortcut_short_deco`. Entries for removed keys in
  `test/l10n/kept_english_values.dart` go with them.
- In the docs: the Deco Calculator row and section in `docs/user/planning.md`
  and its mentions there and in `docs/user/settings.md`; the route row in
  `docs/developer/navigation.md`. `docs/contributing/roadmap.md` section 11.2
  is marked retired with a pointer to this issue. Past specs, plans and release
  notes are history and stay as written.

## What is kept

- The tissue chart (`TissuePressureBarChart`). It belongs to the dive log and
  is used by its tissue loading card.
- Correction, found while building: this section first listed `DecoInfoPanel`
  as kept because the dive log used it. It did not; the calculator was its
  only caller. With the maintainer's approval it was removed too, with its
  test and the two text keys only it read (`diveLog_deco_title`,
  `diveLog_deco_totalDecoTime`).
- Text keys that other screens borrowed keep their current names, so no
  translation file changes for a rename: `decoCalculator_waterType` and
  `decoCalculator_waterType_custom` (Settings, the planner's environment
  section, the MOD, Best Mix and Density calculators) and
  `decoCalculator_diveParameters` (the gas consumption calculator). The builder
  confirms the exact kept set by searching `lib/` for each key before deleting
  it.
- Planner methods the calculator called (`addSimplePlan`, `updateAltitude`,
  `updateWaterType`, `updateRates`) stay where the planner still uses them. Any
  that turn out to have no caller left are removed.

## Redirects

| Old entry point | Now |
| --- | --- |
| `/planning/deco-calculator` | Redirects to `/planning/dive-planner`. |
| `/planning?tool=deco-calculator` (desktop hub with the tool selected) | Redirects to `/planning/dive-planner`. |
| `/shortcut/deco-calculator` | Redirects to `/shortcut/dive-planner`. |
| A saved "Deco" nav shortcut | Reads as the Dive Planner shortcut, in the same slot. Dropped if the Dive Planner shortcut is already in the order. |

Details:

- The route redirect follows the existing `gps-logger` precedent in
  `app_router.dart`: a `GoRoute` with only a `redirect`. Its path stays in
  `view_only_routes.dart`, as `/planning/gps-logger` does, so a view-only
  browser is redirected too. The planner is already view-only reachable.
- The path redirect is a plain redirect. The planner shows the plan it holds,
  or its empty state (with the Quick plan button) when it holds none. It does
  not start a new plan, so it can never discard unsaved work.
- The saved shortcut is handled by a new one-way map of retired shortcut ids to
  their replacements (`deco-calculator` to `dive-planner`), read by
  `normalizeNavOrder` and by the `/shortcut/:id` route. It is separate from
  `kRenamedNavIds` on purpose: that map's old ids are written back next to the
  new ones by `withLegacyNavIds` so an older build keeps the slot, and doing
  that here would make an older build show a Deco shortcut for every diver who
  pinned only the Dive Planner. A downgrade therefore loses the slot, which is
  acceptable.
- The Dive Planner shortcut opens a fresh plan unless the planner holds unsaved
  work (`PlanCanvasPage(startFresh: true)`, issue #5872). The converted
  shortcut inherits that.

## Edge cases

- **Both shortcuts pinned.** The retired id maps to an id already in the order,
  so it is dropped as a duplicate and the order closes up.
- **Phone bottom bar.** A converted shortcut keeps its position, so it stays in
  the bottom bar or the More sheet wherever it was.
- **Desktop.** The Dive Planner takes the whole window and has no detail-pane
  form, so the `?tool=` redirect leaves the hub for the planner page.
- **Other code that names the calculator.** Comments and tests that use the
  calculator as their example (`nav_selection.dart`, `nav_destinations.dart`,
  `start_new_plan.dart`, `simple_plan_dialog.dart`, the router and planning
  tests) are updated to a tool that still exists or reworded.

## Testing

- Router: the three redirects, including in view-only mode.
- `normalizeNavOrder`: a stored retired shortcut becomes its replacement in
  place; it is dropped when the replacement is already present; unknown
  shortcut ids are still dropped.
- Planning hub: the card is absent and `?tool=deco-calculator` no longer builds
  a tool pane.
- Existing tests that referenced the calculator are updated or removed with it.

## Calls made by the author, for the maintainer to check

- The path redirect does not start a fresh plan (safer than risking a held
  plan; the shortcut path already has the fresh-start rule).
- Retired shortcut ids get their own one-way map instead of `kRenamedNavIds`.
- No in-app removal notice.
- Past design docs and release notes are left untouched.

## Related items, decided outside this change

- PR #6097 (fixed-ppO2 CCR mode for the calculator) has no screen to land on
  after this. The planner already supports CCR.
- Issue #1267 (calculator below 60 m) is answered by the planner, which has no
  60 m limit.

What is posted on either is the maintainer's decision.
