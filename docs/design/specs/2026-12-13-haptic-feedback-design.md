# Haptic feedback across the app

Issue: #5715

## Goal

On iOS and Android, Submersion gives a tactile cue where it confirms an action
or marks a boundary, including a bump when a list is scrolled into its top or
bottom edge. Haptics report something the diver would otherwise only notice by
looking; they are not an effect for every tap. One device-wide switch turns
them all off.

## Starting point

- Flutter's `HapticFeedback` (`lightImpact`, `mediumImpact`, `heavyImpact`,
  `selectionClick`, `vibrate`) works on iOS and Android only.
- Three direct calls exist today: copying a value
  (`lib/shared/utils/clipboard_copy.dart`), and range selection and press
  hover in `lib/shared/widgets/drag_select_grid_view.dart`.
- There is no central place and no setting.

## Building blocks

### 1. `AppHaptics` and `HapticsScope`

`lib/shared/haptics/app_haptics.dart`.

- `HapticsScope` is an `InheritedWidget` in the `MaterialApp.router` builder
  that carries the setting. No global mutable state, so tests need nothing
  restored.
- `AppHaptics.of(context)` returns a small value object holding whether haptics
  fire. It is read before any `await`, so a caller that finishes later (the
  clipboard copy) never touches a disposed context.
- Intents, not strengths:

  | Intent | Feedback | Used for |
  |---|---|---|
  | `selection()` | `selectionClick` | selection changes, a stepped value moves, a list hits its edge |
  | `confirm()` | `mediumImpact` | an action happened: copied, lifted, refreshed, deleted |
  | `success()` | `lightImpact`, then `lightImpact` 100 ms later | a longer operation finished |
  | `warning()` | `heavyImpact` | an operation failed, a plan limit was newly crossed |

- Fires only when the setting is on, the app does not run on the web, and the
  target platform is iOS or Android. Outside a `HapticsScope` (pop-out
  window, isolated widget tests) the default applies: on.

### 2. Setting

- `AppSettings.hapticFeedbackEnabled`, default `true`, stored as the
  device-local SharedPreferences key `haptic_feedback_enabled` (same shape as
  `counterdiffusionShowAll`): written with the device prefs, kept across a
  diver switch, not synced, not per diver.
- A `SwitchListTile` "Haptic feedback" at the end of the general appearance
  tiles (`AppearanceGeneralTiles`), shown only on iOS and Android outside the
  web.
- System settings (Android touch feedback, iOS system haptics) still mute the
  feedback underneath.

### 3. List edge bump

`lib/shared/haptics/scroll_edge_haptics.dart`, one
`NotificationListener<ScrollNotification>` in the app builder, so no list
changes.

Per scrollable (keyed by the notification's context), it tracks the edge the
position last rested on:

- `ScrollStartNotification`: remember the edge the list starts from (or none)
  and clear the "user moved it" flag.
- `UserScrollNotification` with a direction other than idle: the user moves
  this list (drag, and the fling that follows it).
- `ScrollUpdateNotification` / `OverscrollNotification`: work out the edge the
  position is at. Android's clamping and stretch physics report an
  `OverscrollNotification` (its sign gives the edge); iOS's bouncing physics
  report the position passing `minScrollExtent` / `maxScrollExtent`. When the
  user moves the list and the edge differs from the last one, fire
  `selection()` and remember it. Once the position is clearly inside again,
  forget the edge.

Consequences, each intended:

- Fires once per arrival: bouncing back from an iOS overscroll lands on the
  same edge and stays silent.
- A list resting at its top that is pulled further down does not fire, so
  pull-to-refresh is not doubled.
- Drags and the fling after them fire; a programmatic `animateTo`/`jumpTo`
  (scroll-to-top, restoring a position) does not, because it sends no user
  scroll direction.
- Horizontal scrollables and lists without scroll extent never fire.

### 4. Call sites

- **Existing:** clipboard copy (`confirm`), drag-select start (`confirm`),
  range growth and press hover (`selection`) move to `AppHaptics`.
- **Pull-to-refresh:** every `RefreshIndicator` (11) fires `confirm()` when the
  refresh starts.
- **Reordering:** every `ReorderableListView` and `SliverReorderableList` fires
  `confirm()` on lift (`onReorderStart`) and `selection()` on drop
  (`onReorderEnd`).
- **Sliders:** `selection()` per step for sliders with divisions, and at the
  min and max only for continuous sliders, through one helper
  (`hapticSliderChanged`) applied to the shared slider widgets (`UnitSlider`,
  planner ppO₂/END/density/depth/time sliders) and the remaining sliders that
  set `divisions`.
- **Dive computer download:** `selection()` when the download starts after
  connecting, `success()` when complete, `warning()` on error.
- **Import wizard:** `success()` when the import result arrives, `warning()`
  when it carries an error.
- **Backup and restore:** `success()` on `success` / `restoreComplete`,
  `warning()` on `error`.
- **Manual sync:** `success()` / `warning()` when a sync the user started from
  the sync settings finishes.
- **Planner:** `warning()` when the active plan outcome gains an issue type of
  severity warning or worse that it did not have before, for the same plan.
  Not on opening a plan or switching plans.
- **Delete with undo:** `confirm()` where a delete shows its undo snackbar.

## Decisions

Cross-examination of the concept against the code (13.12.2026).

1. **Where the setting lives.** Device-local SharedPreferences inside
   `AppSettings`, not a per-diver column. Rejected: a `diver_settings` column
   (needs a migration and sync, yet the question is about the phone in hand,
   not the diver).
2. **How call sites reach the setting.** An `InheritedWidget` read through
   `context`. Rejected: a static global toggled from a provider (global
   mutable state, which tests must restore, issue #2500) and a Riverpod-only
   API (the clipboard helper and `DragSelectGridView` have no `ref`).
3. **Web.** No haptics on the web, even in a phone browser, where Flutter maps
   `HapticFeedback` to `navigator.vibrate`. The issue scopes the feature to
   the native apps.
4. **Edge bump on nested lists.** A nested list that hands its overscroll on
   (`overscroll_handoff.dart`) fires once at its own edge; the outer list
   fires only when it reaches its own edge later. Two real edges, two bumps,
   never two for one. Rejected: suppressing nested lists (their edge is the
   moment the outer list takes over, which is worth feeling).
5. **Edge bump when already at the edge.** A list resting at an edge does not
   fire when pulled further. Rejected: firing on every overscroll (doubles
   with pull-to-refresh and buzzes on every tug).
6. **Long-press menus.** Left as they are. Flutter's `Feedback.forLongPress`
   already vibrates on Android and plays a heavy impact on iOS for `InkWell`
   and `ListTile` with `enableFeedback`. Adding ours would double it.
7. **Switches, checkboxes and segmented buttons.** Not in this change. Their
   result shows under the finger, the Material widgets have no theme hook for
   haptics, and the ~400 inline call sites would need a wrapper migration out
   of proportion to the gain. A follow-up can add an app-wide wrapper.
8. **Dive profile cursor.** Not in this change. The cursor follows the
   nearest sample and has no snapping to stops, gas switches or max depth, so
   there is nothing discrete to tick on; a tick per sample would buzz
   continuously. It belongs with a snapping feature.
9. **Entering multi-select by long press.** Already covered: lists enter
   selection through the Select control or a modifier click, and the only
   long-press entry (`DragSelectGridView`) already fires.
10. **Background work.** Results reach the diver only through the open screen
    that shows them (`ref.listen` in the page), so nothing buzzes for work the
    diver did not watch. Rejected: firing from the notifiers.
11. **`success()` shape.** Two light taps 100 ms apart, the closest Flutter
    gets to iOS's notification success pattern without a plugin.
12. **Tests.** Unit and widget tests for `AppHaptics`, the scope, the edge
    listener (both physics, once per arrival, programmatic scrolls, short
    lists, horizontal lists), the slider helper and the setting; plus one
    widget test per kind of call site rather than per file, since the call
    sites share the helpers.

## Out of scope

- Custom vibration patterns or durations (would need a plugin).
- Haptics on desktop and web.
- Switches, checkboxes, segmented buttons and the profile cursor (decisions 7
  and 8).
