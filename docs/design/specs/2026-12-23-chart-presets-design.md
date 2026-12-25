# Dive profile chart presets: design

Release: v1.8.9. Issue: #5504. Size: a project (one synced table, two settings
pages, one addition to the chart options dialog, one rule resolver).

## Intent

What the dive profile chart shows when a dive opens comes from one set of
switches per diver. Divers who dive in more than one way (open circuit and
rebreather, recreational and technical) want a different set of lines for each,
and today the only way to change is to flip many switches in Settings, or in
the chart options dialog on every dive.

This change turns the single set into a list of named presets per diver. A
preset can be picked on the chart with one tap, and it can carry a rule that
picks it automatically for the dives it suits.

**Goals**

- A diver can create, edit, duplicate, reorder and delete named presets.
- A preset can be applied from the chart options dialog, and the current view
  can be saved as a preset from there.
- A preset can carry a rule on dive mode, helium and deco obligation. When a
  dive opens, the first preset whose rule matches is used, else Default.
- Presets sync between a diver's devices and are part of a backup.

**Not in this change**

- Rule conditions beyond mode, helium and deco (dive type, depth, site).
- Ready-made example presets. Only Default exists until the diver adds one.
- Moving the data sources (NDL, TTS, CNS, GTR, deco stops) into presets. They
  stay global, because the safety review and Insights read them.
- Removing or migrating the existing default columns in diver settings.
- Presets on the Home "Latest profile" panel or the planner's logged dive
  chart. Both keep their own fixed set of lines.
- Remembering a preset per dive.
- Exposing presets through agent access.

**What would make it a failure**

- A diver who never adds a preset notices any difference in what the chart
  shows, or in how toggles carry over from one dive to the next.
- A preset changes a safety review or Insights result.
- Lines appear and then vanish after a dive opens.
- Sync loses a preset, duplicates one, or an older app version stops working.

## Approaches

| Approach | Trade-off |
| --- | --- |
| **Default stays in the settings columns; named presets in a new synced table (picked)** | No data migration and nothing an older version reads has moved. Two save paths behind one preset interface, and a metric added later still needs a settings column for Default |
| Every preset in the new table, Default included (the issue's sketch) | One storage shape. Needs a migration, a fixed Default id per diver, and two-way mirroring between the Default row and the columns while older versions still sync |
| Named presets as one JSON column on diver settings | No new table. Diver settings merge as a whole row, so a preset edit is lost when any setting changes on another device first |

Picked by the maintainer: the first. It keeps the promise that nothing changes
for a diver with no named presets by not touching their data.

Decisions the maintainer made along the way:

- Rule conditions are dive mode, helium and deco obligation.
- When the choice of preset hinges on a deco verdict that is not ready, the
  chart waits and applies the preset once, rather than drawing and switching.
- The picker in the chart options dialog is a single preset row that opens a
  menu (not a row of chips).

## What a preset holds

A preset holds 36 on/off switches and one choice:

- The 31 switches of today's Default Visible Metrics page. This includes
  ascent rate colours, which is already one of them.
- Five marker switches that live on the Appearance page today: max depth
  marker, pressure threshold markers, gas switch markers, late gas switches
  and gas timeline.
- The right axis metric.

It holds nothing else. The data sources, the O2 cell unit, the zoom mode, the
metric colours and the "show all" counterdiffusion choice stay where they are.

One list in code names every switch once (its storage key, its settings field
for Default, its chart state field, its label and its group). The editor, the
Default adapter, "apply preset", "save current view" and the "N shown" count
all read that list, so they cannot disagree. Today the count on the Appearance
page includes 29 of the 31 switches; this removes that drift.

### Default

Default is the existing diver settings columns, shown as a preset. It has a
fixed localized name, no rule, cannot be deleted or reordered, and is always
last in the list. Editing Default writes the same columns through the same
settings setters as today. No column is added, removed or rewritten.

### Named presets

Named presets live in a new synced table, `chart_presets`, shaped like
`ConnectionMaps`: `id`, `diverId` (cascade on diver delete), `name`, `config`
(JSON text), `sortOrder`, `createdAt`, `updatedAt`, `hlc`.

`config` is one JSON object:

```json
{
  "v": 1,
  "values": { "temperature": true, "ppO2": false },
  "rightAxisMetric": "ppO2",
  "rule": { "modes": ["ccr"], "helium": "with", "deco": "deco" }
}
```

- A switch missing from `values` reads as the app's built-in default for that
  switch, so a metric added later needs no rewrite of stored presets.
- Keys a build does not know are kept when it rewrites the object, so an older
  build editing a preset does not erase a newer build's switch.
- A `rightAxisMetric` a build does not know reads as the built-in default.
- A rule holding a key or value a build does not know never matches on that
  build. The preset stays usable by hand and is never deleted.
- Names are trimmed, 1 to 40 characters. Two presets may share a name.

## Rules

A rule has up to three conditions. Every condition it sets must match.

| Condition | Choices | Matches when |
| --- | --- | --- |
| Dive mode | any of OC, CCR, SCR, Gauge; none picked means any | the dive's mode is one of those picked |
| Helium | Any, With helium, Without helium | "with": at least one tank on the dive has helium above zero. A dive with no tanks is "without" |
| Deco | Any, Deco dives, No-deco dives | the dive's deco verdict is the one picked |

A rule with no condition set is not a rule: the preset is only ever picked by
hand. Default has no rule.

**Deco verdict.** It must be the answer Insights gives for the same dive: the
recorded signal first (the classification in
`InsightsRepository.scanRecordedDecoSignals`), and where that says "compute",
`ProfileAnalysis.hadDecoObligation` from the dive-level analysis
(`profileAnalysisProvider`), never from the analysis of whichever computer's
profile is on screen. A dive with no profile, or whose analysis fails, has no
verdict; it matches "Any" only.

**Order.** Presets are tried in list order, which the diver sets by dragging.
The first match wins. With no match, Default is used.

## Applying a preset

The chart state is one app-wide value, so "the dive shown" is one app-wide
value too: the dive most recently put on screen by a surface that resolves
presets.

| Surface | Behaviour |
| --- | --- |
| Dive detail page, its pinned profile strip, the fullscreen profile page | Resolves presets for its dive; the dialog has the preset row |
| Dive list profile panel (table view) | The same: moving the highlight to another dive is showing that dive |
| Profile pop-out window | Resolves presets for its dive inside its own container. It writes nothing, so its menu lists the presets but has no "Save current view" and no "Manage presets" |
| Dive Lab charts, the gas switch time sheet | Unchanged: they draw whatever chart state is loaded and never resolve |
| Home "Latest profile" panel, planner logged dive chart | Unchanged: they override the chart state and never apply presets |

**Which preset a dive calls for.** When the dive shown changes, the app
resolves the dive against the list. Mode and helium are known at once.

**Resolved once per showing.** A dive is resolved when it is put on screen,
and finished once if it was pending. It is not resolved again while it stays
on screen, even if its mode, its tanks or its deco verdict change under it
(an in-place edit, a re-import, a gradient factor change, switching the
active computer). The new answer applies the next time the dive is shown.
Lines never change under a diver who is looking at them.

**Carry-over.** The app loads a preset only when the dive shown calls for a
different preset than the previous dive did. When it calls for the same one,
nothing is touched, so toggles carry over exactly as today. A diver with only
Default therefore sees today's behaviour. When the chart state is created
fresh (no chart was on screen), it starts from the preset the dive calls for,
as it starts from the defaults today.

**Loading a preset** sets the 36 switches and the right axis metric, and
clears the session's own right axis pick. It leaves everything a preset does
not hold as it is: sources, computed events, annotations, planned profile,
per-tank pressure toggles, units and zoom.

A preset cannot say "no right axis". Hiding the axis (the dialog's "None")
stays a choice for the session: loading a preset leaves it hidden or shown as
it was, saving the current view stores the metric underneath, and a hidden
axis does not count as "edited". Default has no way to store "none", and a
preset should not be able to hold what Default cannot.

**Waiting on deco.** Resolution walks the list in order. If it reaches a
preset whose mode and helium conditions match and whose deco condition is set
while the verdict is still loading, the result is "pending". While pending the
chart draws the depth line only. When the verdict lands the preset is loaded
once. If it turns out to be the same preset the previous dive called for, the
toggles are put back exactly as they were. Pending ends when the verdict
loads, fails or turns out not to exist; it never lasts past that. A dive whose
resolution never reaches such a preset is never pending.

The named presets are loaded when the app starts, with the settings, so a dive
page does not wait for them. If they are still loading when a chart opens,
that is pending too.

No frame may draw a different preset's lines before the right one loads. The
existing `seedComputedEventsVisibility` handling (#1523) is the precedent for
deciding on the chart's first frame.

**Picking by hand.** Picking a preset in the chart options dialog loads it
now. It does not change which preset the previous dive "called for", so it
carries over like any toggle until a dive opens that calls for a different
preset.

**Edits elsewhere.** When the stored values of the preset in effect change (in
Settings, or by sync), the chart loads the new values, as a settings change
re-seeds the chart today. When the preset in effect is deleted, or the rules
or order change, the current dive is resolved again. Saving from the chart
itself must not reset anything on the chart.

**Readers to move.** Some chart code reads default values straight from
settings and must read the preset in effect on these surfaces instead:
`chart_tank_pressures_provider` (estimated tank pressure),
`showMaxDepthMarkerProvider`, `showPressureThresholdMarkersProvider` and the
default right axis metric.

## Settings

### Appearance page

- "Default Visible Metrics" becomes "Chart presets". Its subtitle is the
  number of presets.
- The right axis metric dropdown and the five marker switches leave this page;
  they are now in the preset editor. Zoom, pin profile on scroll, metric
  colours and the fullscreen tile stay.
- The old `/settings/default-metrics` route redirects to the new list.

### Chart presets page

Built to the Settings management convention (the Dive Roles page shape):

- A line of help at the top: the first preset whose rule matches a dive is
  used.
- One row per named preset, in order, with a drag handle, the name, and a
  subtitle giving the rule in words and how many switches are on ("CCR, with
  helium · 19 shown"; "Picked by hand · 6 shown").
- Two row actions only: edit and delete icons. Delete shows an undo snackbar,
  as saved Connections maps do.
- Default as the last row, with no drag handle and no delete; subtitle "Used
  when no rule matches".
- An extended "Add preset" button at the lower right. It asks for a name,
  creates the preset with Default's values and no rule at the end of the list,
  and opens the editor.

### Preset editor

- Name field (not shown for Default). An empty name is rejected and the old
  one kept.
- "Use automatically" (not shown for Default): dive mode chips (OC, CCR, SCR,
  Gauge), helium (Any, With, Without), deco (Any, Deco dives, No-deco dives),
  and one sentence under them saying what the rule does, or that the preset is
  picked by hand.
- The four switch groups of today's page, in today's order, then a new
  "Markers and axis" group with the five marker switches (keeping their
  subtitles) and the right axis metric.
- Duplicate in the app bar. It creates "<name> copy" with the same values and
  no rule, placed after the original.
- Every change saves at once, as today's page does.

## Chart options dialog

On the surfaces listed above, the dialog gains one row at the top:

```
[icon]  Tech CCR   edited                v
```

- It names the preset in effect. "edited" shows when the chart's switches
  differ from that preset's stored values.
- Tapping it opens a menu: the presets in list order with Default last and a
  check on the one in effect, then "Save current view" and "Manage presets".
- Picking the checked preset again reloads its stored values.
- "Manage presets" closes the dialog and opens the Chart presets page.
- "Save current view" opens a small dialog with two choices: save as a new
  preset (name field), or replace an existing one (a list, with the preset in
  effect preselected; Default can be replaced). A new preset has no rule and
  goes at the end of the list. Replacing keeps the target's name and rule.
  Either way the saved preset becomes the one in effect.
- The whole chart state is saved, including switches the dialog hides because
  this dive has no data for them, so saving from a recreational dive does not
  switch off the helium lines of a trimix preset.

The row is absent where the chart state is overridden (Home, planner). In the
pop-out window the menu has the presets only.

## Sync, backup and schema

- `chartPresets` is a new synced entity handled as `connectionMaps` is: a
  clock per row, a pending mark on every write, a tombstone on delete, and
  restore-from-undo removing the tombstone in the same transaction.
- A new synced table must be listed in six repo-wide guards: agent write
  coverage, the record catalog (as unexposed, with a reason), sync parent
  refs, the clock-guarded entity pin, the conflict field catalogue, and demo
  data coverage (excluded with a reason).
- Backups include the table. A backup taken before this change restores with
  no named presets and Default from its columns, with no special handling.
- Diver delete cascades. Diver merge treats presets as it treats saved
  Connections maps.
- One schema rung adds the table; the table goes in
  `lib/core/database/tables/` and the rung and its helpers in `migrations/`.
  The rung number is the next free one on main and across open PRs at push
  time.
- Older versions ignore the new entity and keep reading the default columns,
  as they did when `connectionMaps` was added. The builder confirms this
  against the sync apply path before relying on it.

## Constraints

- Colours, type, spacing and radii come from the APIs in
  `docs/developer/ui-conventions.md`.
- Check each page with no named presets and with thirty, with 40-character
  names, at phone and desktop width.
- Check resolution on: an OC no-deco reef dive, a CCR trimix deco dive, a
  gauge dive, a dive with no tanks and a dive with no profile.
- Files stay under 800 lines; `before_open.dart` and `dive_migrations.dart`
  are at that limit, so new code goes in its own part file.
- User-facing strings are added to every ARB file.

## Left to the builder

- Provider and class names, and how the chart state learns which dive it
  shows.
- How "pending" masks the chart without losing the toggles underneath.
- Route names for the list and editor.
- Wording of labels, help text and the rule sentence.
- Whether the user guide has a page naming Default Visible Metrics that needs
  updating.

## Calls made while writing this (not the maintainer's)

- The dive list profile panel resolves presets as the dive page does, and the
  pop-out window resolves them without the two menu actions that write.
- A dive is resolved once per showing and not again while it stays on screen.
- A preset cannot hold "no right axis".
- Delete uses an undo snackbar and no confirmation dialog.
- Two presets may share a name.
- "Add preset" starts from Default's values; Duplicate drops the rule.
- Presets are not exposed through agent access and are not seeded in demo
  data.
