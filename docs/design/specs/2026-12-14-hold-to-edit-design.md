# Hold a list row to edit it

Issue: #5732. Builds on #5720 (haptic feedback, `AppHaptics`).

## Goal

Holding a row in one of the record lists opens that record straight in edit
mode. A ring fills under the finger while it holds, with haptics that feel
like charging; when the ring is full a firm detent follows and the editor
opens. Today editing takes two steps: open the detail page, then unlock it.

## Where it applies

The ten lists whose detail route opens unlocked with `?mode=edit`
(`openUnlocked` in `app_router.dart`; every `/edit` subroute is only a legacy
redirect to it):

| List | Row widgets | Route |
|---|---|---|
| Dives | `DiveListTile`, `CompactDiveListTile` (through `DiveListItem`) | `/dives/:id?mode=edit` |
| Dive sites | `SiteListTile`, `CompactSiteListTile`, `DenseSiteListTile` | `/sites/:id?mode=edit` |
| Equipment | `EquipmentListTile`, `DenseEquipmentListTile` | `/equipment/:id?mode=edit` |
| Equipment sets | `EquipmentSetTile` | `/equipment/sets/:id?mode=edit` |
| Buddies | `BuddyListTile`, compact, dense | `/buddies/:id?mode=edit` |
| Certifications | `CertificationListTile` | `/certifications/:id?mode=edit` |
| Courses | `CourseCard` | `/courses/:id?mode=edit` |
| Dive centers | `DiveCenterListTile`, compact, dense | `/dive-centers/:id?mode=edit` |
| Documents | `DocumentTile` | `/documents/:id?mode=edit` |
| Species | `SeenSpeciesTile`, `SpeciesCard` | `/species/:id?mode=edit` |

## Design

### `HoldToEdit`

One shared widget, `lib/shared/widgets/hold_to_edit/hold_to_edit.dart`,
wraps a row:

```dart
HoldToEdit(
  onEdit: selectionMode ? null : () => openForEdit(id),
  child: tile,
)
```

- A `RawGestureDetector` with a `LongPressGestureRecognizer` of
  `holdDelay` (300 ms), limited to touch and stylus. Until the delay runs out
  the row's own tap and the list's scroll compete as before, so a scroll or a
  quick tap is untouched. Once the long press is accepted it wins the arena:
  releasing the finger no longer resolves as a tap.
- On acceptance a ring appears under the finger, in an `OverlayEntry` so the
  row's clip does not cut it, and fills over `fillTime` (800 ms) with an
  `AnimationController`.
- Releasing before the ring is full, moving the finger more than the touch
  slop, or the recognizer being cancelled: the ring runs back and nothing
  happens.
- Ring full: a detent, then `onEdit`. The ring fades out.
- `onEdit == null` (multi-select active, or no editor): the widget adds no
  recognizer at all, so the row behaves exactly as today.

### Haptics: `ChargeHaptics`

Driven by the ring's progress, in `lib/shared/haptics/charge_haptics.dart`:

| Progress | Feedback | Interval |
|---|---|---|
| 0–30 % | `selection()` | 120 ms |
| 30–60 % | `pulse()` | 80 ms |
| 60–100 % | `pulse()` | 50 ms |
| full | `detent()` | once |

A cancel gives no feedback. Gated by `AppHaptics`, so the setting from #5720
turns it off.

### Opening the editor

`onEdit` pushes the detail route with `?mode=edit`, the same location every
legacy `/edit` redirect resolves to. It passes the app exit guard first, as
the tap path does.

### Accessibility

- Every wrapped row gets a `CustomSemanticsAction` "Edit" that calls
  `onEdit` directly, so screen readers and switch control reach the editor
  without holding.
- With `MediaQuery.disableAnimations` the ring does not sweep: it fills in
  four steps, one per quarter of the fill time.

### Look

The ring follows `docs/developer/ui-conventions.md`: colour from the colour
scheme (`primary` on a `surfaceContainerHighest` track), a fixed size of 56
logical pixels centred on the finger, and a short fade in and out.

## Decisions

1. **Long press is back, with a new purpose.** #1021 removed long-press from
   list rows because it entered multi-select; multi-select stays behind the
   Select button. The hold now opens the editor instead. Consequence: a held
   row no longer acts as a tap on release; the two tests that assert that are
   rewritten to the new behaviour.
2. **One wrapper at the row build site**, not inside the seventeen tile
   widgets: the eight lists that use `KeyboardListItem` wrap its child, and
   documents and species wrap their tiles directly. Rejected: adding a
   long-press parameter to every tile, which repeats the logic seventeen
   times.
3. **Table view is out.** Its cells already use long-press for the column
   filter menu.
4. **Media library is out.** Long-press there drags a selection and marks a
   moment on the profile.
5. **Touch and stylus only.** A mouse keeps double-click and the context
   menu; a held mouse button would otherwise open editors by accident.
6. **Selection mode disables the gesture**, so a held row in multi-select
   behaves as today.
7. **Haptic ramp on Android.** Flutter maps `mediumImpact` to Android's weak
   keyboard tap, below `lightImpact`, so the ramp uses `selection()` then
   `pulse()` at a growing rate, and the firm `detent()` at the end, rather
   than `mediumImpact`. On iOS the same intents rank in the same order.
8. **Push, not the master-detail pane.** On a wide layout a tap highlights the
   row and fills the pane; the hold pushes the editor route like a narrow
   layout does, since the pane opens locked and the gesture's point is to
   skip that step.
9. **Species: the seen-species list only.** The species catalog management
   page already carries an edit button on every row and has its own
   selection mode; it keeps them.
10. **Hold delay and fill time are constants** in `HoldToEdit` (300 ms and
    800 ms), tuned on a phone. 1.1 s in all is long enough that a slow tap
    never triggers it and short enough to stay a shortcut.
