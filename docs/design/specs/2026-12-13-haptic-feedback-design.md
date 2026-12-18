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
  | `pulse()` | `lightImpact` | a scrubber thumb passes an entry |
  | `detent()` | `vibrate` on Android, `heavyImpact` on iOS | a scrubber thumb crosses a labelled boundary or reaches an end |
  | `confirm()` | `mediumImpact` | an action happened: copied, lifted, refreshed, deleted |
  | `success()` | `lightImpact`, then `lightImpact` 100 ms later | a longer operation finished |
  | `warning()` | `heavyImpact` | an operation failed, a plan limit was newly crossed |

- Fires only when the setting is on, the app does not run on the web, and the
  target platform is iOS or Android. Outside a `HapticsScope` it stays
  off (see decision 17).

### 2. Setting

- `AppSettings.hapticFeedbackEnabled`, default `true`, stored as the
  device-local SharedPreferences key `haptic_feedback_enabled` (same shape as
  `counterdiffusionShowAll`): written with the device prefs, kept across a
  diver switch, not synced, not per diver.
- A `SwitchListTile` "Haptic feedback" in a "Haptics" group at the end of
  Settings > Notifications (`HapticFeedbackSettingsGroup`), shown, header and
  all, only on iOS and Android outside the web. There the section subtitle
  reads "Service reminders & haptics".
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
  (`AppHaptics.slider`) wrapping the `onChanged` of every `Slider` in the app
  (65 sites, shared wrappers such as `UnitSlider` included). The two
  `RangeSlider`s (the connections timeline and a GPS track's range) use
  `AppHaptics.rangeSlider`, the same rule per thumb.
- **List scrubber:** the thumb at the edge of the dive list and the media
  library (`ListScrubber`) confirms when grabbed, pulses with `pulse()`
  over the entries it passes, and gives the firm `detent()` at each
  boundary of the labels beside its track and at either end
  (`ScrubberHaptics`, see decision 18).
- **Dive computer download:** `selection()` when dives start to arrive
  (the phase turns to downloading), `success()` when complete, `warning()` on
  error, in `DownloadStepWidget`, the one screen that shows a download.
- **Import wizard:** `success()` when the import result arrives, `warning()`
  when it carries an error.
- **Backup and restore:** `success()` on `success` / `restoreComplete`,
  `warning()` on `error`.
- **Manual sync:** in `runSyncNow`, the one entry for a sync the diver
  starts: `success()` when it ends idle or successful, `warning()` on an error
  or conflicts.
- **Planner:** `warning()` when the live plan's outcome gains an issue type of
  severity warning or worse that it did not have before, for the same plan.
  Not on opening a plan or switching plans.
- **Delete with undo:** `confirm()` where a bulk delete of dives or sites
  shows its undo snackbar.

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

13. **Planner: live plan, not the previewed contingency.** The warning follows
    `planOutcomeProvider`, the plan as edited. Rejected:
    `activePlanOutcomeProvider`, which also changes when the diver merely
    previews a contingency, and would buzz for a tap that edits nothing.
14. **Sync conflicts.** A sync that ends with conflicts warns: it went
    through, but it needs the diver. A sync queued behind one in flight ends
    still running and stays silent, since its result comes later.
15. **Which deletes.** Only the dive and site bulk deletes show a delete with
    Undo; the other undo snack bars follow a merge, a reset, a retype or a
    view change, which are not deletes. They keep their snack bar alone.
16. **Sliders all at once.** The helper wraps every `Slider` rather than a
    chosen few: a slider that ticks next to one that does not would feel
    broken. Continuous ones (scrubbers, volume) tick only at their ends, so
    they stay quiet while sliding.
17. **No scope, no haptics.** `AppHaptics.of` stays silent without a
    `HapticsScope`. The app shell puts one above every route, dialog and
    overlay, so this only affects the startup screen, the desktop-only
    pop-out windows and widgets pumped on their own in tests. Rejected:
    defaulting to on, as the first version did. Every widget test then got
    haptics it did not ask for, and one that ended right after an operation
    succeeded failed on the pending timer of the second `success()` tap,
    in test files that know nothing about haptics. Tests that check haptics
    wrap their widget in `withHaptics` from `test/support`.
18. **List scrubber: entries pulse, labels detent.** Every entry the thumb
    passes gives a short click (`pulse()`, a light impact), at most one per
    40 ms, so a fast drag hums as an even pulse instead of a continuous
    buzz. Crossing a boundary of the buckets its track is labelled with (a
    month or a year by date, a letter by site, a step by depth) gives the
    firmest single feedback (`detent()`), and so do both ends. How a
    boundary stands out depends on how fast the finger moves, as over a
    ribbed surface: below about 2.5 cm a second (150 logical pixels, smoothed
    over the drag) the pulse pauses for 120 ms after each detent; above it the
    pulse runs on through the detents, which then feel like bumps in a hum.
    Rejected: judging the pace by how often boundaries pass, which made the
    same finger speed feel different on a log of three years and of thirty. Boundaries closer than 120 ms drop their detent and pulse
    like an entry, so a sweep over many years never becomes an even thumping
    (on a phone the first pause-always version left only the years to feel
    on a fast drag).
    The drop adds nothing, since the list already jumps there. Android ranks
    its feedback constants differently from iOS (`mediumImpact` is a weak
    keyboard tap there, `selectionClick` a faint clock tick), so
    `detent()` uses the long press feedback behind `vibrate` on Android
    and `heavyImpact` on iOS, where `vibrate` is a long system buzz.
    Tuned on a phone: a first version with `selectionClick` every 70 ms and
    a `lightImpact` detent was too faint, and its years too close to the
    entries. Rejected: a tick per entry without a pulse limit, and
    boundaries alone, which were too sparse between them.
19. **Where the switch lives.** A Haptics group at the end of Settings >
    Notifications, as iOS (Sounds & Haptics) and Android (Sound & vibration)
    file vibration with alerts. Rejected: Appearance (its subtitle is "Theme &
    display", and every other general tile changes how the app looks, not
    how it feels) and a top-level Haptics section (it would only ever hold
    this one switch).

## Out of scope

- Custom vibration patterns or durations (would need a plugin).
- Haptics on desktop and web.
- Switches, checkboxes, segmented buttons and the profile cursor (decisions 7
  and 8).
