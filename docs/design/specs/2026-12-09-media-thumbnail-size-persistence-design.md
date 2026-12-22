# Remember the media library's thumbnail size (issue #5583)

## Intent

The media library's thumbnail size slider (issue #3297) resets to the middle
stop on every launch. The view mode and sort order are remembered; the
thumbnail size should be too, so a diver who prefers larger or smaller
thumbnails sets it once.

## Goals

- The slider stop survives an app restart.
- Every way of changing the size (the toolbar slider, wide or narrow, and
  the modifier-plus-wheel zoom) is remembered.

## Non-goals

- Syncing the size between devices.
- A size per diver.
- Remembering the held row height (the height kept steady while the window
  resizes); it stays session-only.

## Decisions

- **Device-local (decided by the maintainer).** A stop's pixel size depends
  on the pane width (stops run from 64 px to half the pane), so a phone and a
  desktop each keep their own. The key joins `deviceLocalSettingsKeys`, which
  keeps it out of sync staging, export, import and the change log.
- **What is stored:** the slider stop, 0 to 6, as a decimal string, under
  `media_library_thumbnail_step` in the key-value `settings` table, through
  `AppSettingsRepository.getRawSetting` / `setRawSetting`.

## Approaches

1. **Persist in `MediaThumbnailScaleNotifier` (chosen).** Read the key once
   at start-up and write it on each step change, the same shape as
   `MediaLibraryViewModeNotifier` and `MediaLibrarySortNotifier`.
2. A column in the synced `diver_settings`. Ruled out: the size is
   device-local, and it would need a schema change.
3. SharedPreferences. Ruled out: every other library view setting lives in
   the `settings` table, which already has device-local handling.

## Behaviour

- Start-up: a stored value that is exactly the text written for a stop
  (`"0"` to `"6"`) replaces the default and drops any held row height, so
  the rows are measured again at the restored stop. Anything else (missing,
  non-numeric, out of range, or padded such as `"03"`) keeps the middle
  stop.
- If the diver changes the size before the start-up read finishes, the read
  does not overwrite that choice.
- A step at either end of the slider that changes nothing writes nothing.
- `docs/user/multi-device-sync.md` lists the key as device-local, and the
  audit comment above `deviceLocalSettingsKeys` names it.

## Left to the builder

Test layout and naming, following the existing
`media_thumbnail_scale_test.dart`.
