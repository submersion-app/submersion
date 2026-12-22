# Profile Pop-out Tracks the Media Viewer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** While the main window's media viewer shows a photo or plays a video, a following profile pop-out switches to that item's dive and its cursor sits on (or follows) the item's moment; closing the viewer clears the cursor and restores the dive.

**Architecture:** `PopOutHost` (main window) gains a "media moment" pair of methods that reuse the existing `showDive` and `cursor` messages. A new `PopOutMediaReporter` widget wraps the viewer body and calls them as the shown item, its moment and the playback second change. The pop-out window's code is unchanged.

**Tech Stack:** Flutter 3.47, Riverpod (`core/providers/provider.dart`), `video_player`.

**Spec:** `docs/design/specs/2026-12-04-pop-out-tracks-media-design.md`

## Global Constraints

- Desktop only: does nothing unless `popOutAvailableProvider` is true and the pop-out is open.
- Positions are whole dive seconds (`int`), the unit the windows already share.
- A video's second is `momentSeconds + position.inMilliseconds ~/ 1000` (the corner mini profile's formula, #5143), clamped to `0..maxSeconds` when the dive's profile length is known.
- The pop-out window's code (`PopOutClient`, `PopOutProfileView`) does not change.
- `media_viewer_page.dart` (814 lines) grows by at most a part line, an import and the wrap; the helper goes in a new part file.
- No new user-visible strings.

## Review Focus

1. **A paused or scrubbed video:** the cursor follows the scrub while paused (the controller notifies on seek). Test in Task 2.
2. **A clip that runs past the end of the dive:** the cursor stops at the dive's last second rather than leaving the chart. Test in Task 2.
3. **The video controller arriving after the item is shown** (it is created asynchronously): the reporter starts at the clip's start moment, then follows once the controller arrives. Test in Task 2.
4. **A stale cursor left in the pop-out for the media's dive** after paging to another dive or closing the viewer: the pop-out's `profileReviewProvider` is not auto-disposed, so the clear must reach the pop-out *before* it stops showing that dive. Tests in Task 1.
5. **A viewer covered by another route** (a second viewer pushed over it): only the top viewer reports, and the covered one reports again when uncovered. Test in Task 2.

---

### Task 1: Host media-moment methods

**Files:**
- Modify: `lib/features/pop_out/presentation/providers/pop_out_host.dart`
- Modify: `lib/features/pop_out/domain/cursor_sync.dart` (add `CursorCoalescer.discard()`)
- Test: `test/features/pop_out/presentation/pop_out_host_test.dart`, `test/features/pop_out/domain/cursor_sync_test.dart`

**Interfaces:**
- Produces: `void PopOutHost.showMediaMoment(String? diveId, int? seconds)` and `void PopOutHost.endMediaMoment()`; `void CursorCoalescer.discard()` (drops a pending position, cancels its timer, stays usable).

Behaviour of `showMediaMoment` (no-op while the host is closed):
- On the first call of a media session, remember `mainWindowDiveIdProvider`'s current value as the dive to restore.
- If a different dive's moment was last sent with a non-null second, discard any pending coalesced cursor and send `CursorMessage(oldDive, null)` directly (`_send`, not coalesced, and record it in the echo gate via `shouldSend`) *before* changing the shown dive.
- If `diveId` is non-null, set `mainWindowDiveIdProvider` to it (its listener sends `showDive` synchronously).
- Then `sendCursor(diveId, seconds)` for a non-null `diveId` (coalesced).

Behaviour of `endMediaMoment` (no-op when no media session is active):
- Discard any pending coalesced cursor; if the session's last dive had a non-null second, send `CursorMessage(dive, null)` directly.
- Restore `mainWindowDiveIdProvider` to the remembered dive when that is non-null; forget the session.
- `_closed()` also forgets the session.

- [ ] **Step 1: Write the failing tests** in `pop_out_host_test.dart` (fake_async for the 16 ms coalescer):
  - `media moment switches the shown dive and sends its cursor`: open on `dive-1`; `showMediaMoment('dive-2', 750)`; flush. Expect `sentOf<ShowDiveMessage>()` == `[ShowDiveMessage('dive-2')]` and `sentOf<CursorMessage>()` == `[CursorMessage('dive-2', 750)]`.
  - `paging to another dive clears the old dive before switching`: `showMediaMoment('dive-2', 750)`, flush, `showMediaMoment('dive-3', 60)`, flush. Expect the sent sequence (cursor and showDive messages only) `[ShowDive(dive-2), Cursor(dive-2, 750), Cursor(dive-2, null), ShowDive(dive-3), Cursor(dive-3, 60)]`.
  - `an item with no dive clears the cursor and keeps the dive`: `showMediaMoment('dive-2', 750)`, flush, `showMediaMoment(null, null)`, flush. Last cursor `Cursor(dive-2, null)`; `mainWindowDiveIdProvider` still `dive-2`.
  - `ending restores the dive and clears the cursor, discarding a pending one`: open on `dive-1`; `showMediaMoment('dive-2', 750)`, flush; `showMediaMoment('dive-2', 751)` (not flushed); `endMediaMoment()`; flush. Cursor messages `[Cursor(dive-2, 750), Cursor(dive-2, null)]` (751 never sent); last showDive `dive-1`; `mainWindowDiveIdProvider` == `dive-1`.
  - `media moments do nothing while the pop-out is closed`: no `open()`; `showMediaMoment('dive-2', 750)`; `endMediaMoment()`. `channel.sent` empty and `mainWindowDiveIdProvider` unchanged.
  - In `cursor_sync_test.dart`: `discard drops the pending position and stays usable`: push a, discard, elapse 20 ms, nothing sent; push b, elapse, `[b]` sent.
- [ ] **Step 2: Run** `flutter test test/features/pop_out/presentation/pop_out_host_test.dart test/features/pop_out/domain/cursor_sync_test.dart`. Expected: the new tests FAIL (methods not defined).
- [ ] **Step 3: Implement** `discard()` and the two host methods as described, with session fields `({String? restoreDive, String? lastDive, int? lastSeconds})?`.
- [ ] **Step 4: Run** the same command. Expected: all PASS.
- [ ] **Step 5: Commit** `feat(pop-out): let the main window show a media moment in the pop-out` (stage the four files by path).

### Task 2: PopOutMediaReporter widget

**Files:**
- Create: `lib/features/pop_out/presentation/widgets/pop_out_media_reporter.dart`
- Test: `test/features/pop_out/presentation/pop_out_media_reporter_test.dart`

**Interfaces:**
- Consumes: Task 1's `showMediaMoment` and `endMediaMoment`.
- Produces:
  ```dart
  class PopOutMediaReporter extends ConsumerStatefulWidget {
    const PopOutMediaReporter({super.key, required this.diveId,
      required this.momentSeconds, this.maxSeconds, this.playback,
      this.position, required this.child});
    final String? diveId;            // the shown item's dive, null for none
    final int? momentSeconds;        // the item's synced moment, null when not synced
    final int? maxSeconds;           // the dive's profile length, for clamping
    final Listenable? playback;      // a video's controller, null for a photo
    final Duration Function()? position; // required with playback
    final Widget child;
  }
  ```

Behaviour: returns `child` unchanged. Does nothing unless `popOutAvailableProvider`. Captures the host notifier in `initState` (a `ref` cannot be used in `dispose`). Reports `(diveId, second)` after the frame on first build, and on `didUpdateWidget` when any of `diveId`, `momentSeconds`, `maxSeconds` or `playback` changed (re-subscribing to `playback`). The `playback` listener reports directly, but only when the computed second differs from the last reported. Reports only while its route is current (`ModalRoute.isCurrentOf(context) ?? true`, checked in `didChangeDependencies`, which re-reports on becoming current again). `dispose` removes the listener and calls `endMediaMoment()` in a post-frame callback, ignoring a `StateError` from a disposed container.

- [ ] **Step 1: Write the failing widget tests** with a `ProviderScope` overriding `popOutAvailableProvider` (true) and `popOutHostNotifierProvider` with a recording fake `PopOutHost` subclass whose `build()` returns `true` and whose two methods append to a `calls` list as `'show:<dive>:<seconds>'` and `'end'`:
  - `a synced photo reports its dive and moment`: diveId `d1`, moment 600. After pump: `['show:d1:600']`.
  - `an unsynced item reports its dive with no moment`: moment null. `['show:d1:null']`.
  - `a playing video follows the playback second, once per second`: a `ValueNotifier<Duration>` as `playback`, `position: () => notifier.value`, moment 600, maxSeconds 3000. Set 400 ms, 900 ms, 1200 ms, 5 s. Calls: `show:d1:600`, `show:d1:601`, `show:d1:605` (400 and 900 ms stay at 600).
  - `scrubbing back while paused moves it back`: after 5 s, set 2 s: last call `show:d1:602`.
  - `a clip past the end of the dive stops at the last second`: moment 2990, maxSeconds 3000, position 30 s: last call `show:d1:3000`.
  - `the controller arriving later starts following`: pump with `playback: null`, then rebuild with the notifier at 3 s: calls `show:d1:600`, `show:d1:603`.
  - `paging to another item reports the new item`: rebuild with diveId `d2`, moment 60: last call `show:d2:60`.
  - `removal ends the moment`: pump `SizedBox()` instead, then `pump()`: last call `end`.
  - `a covered viewer stops reporting until uncovered`: put the reporter on a route, push a second route over it, tick the playback: no new call; pop: a `show` call with the current second.
  - `nothing is reported where pop-outs are unavailable`: `popOutAvailableProvider` false: `calls` empty after pump and removal.
- [ ] **Step 2: Run** `flutter test test/features/pop_out/presentation/pop_out_media_reporter_test.dart`. Expected: FAIL (file missing).
- [ ] **Step 3: Implement** the widget in the new file.
- [ ] **Step 4: Run** the same command. Expected: all PASS.
- [ ] **Step 5: Commit** `feat(pop-out): report the media viewer's moment to the pop-out` (stage both files by path).

### Task 3: Mount the reporter in the media viewer

**Files:**
- Create: `lib/features/media/presentation/pages/media_viewer_pop_out.dart` (part of `media_viewer_page.dart`)
- Modify: `lib/features/media/presentation/pages/media_viewer_page.dart` (part line, import of the reporter, wrap `hoverViewer`)
- Test: `test/features/media/presentation/pages/media_viewer_pop_out_test.dart`

**Interfaces:**
- Consumes: Task 2's `PopOutMediaReporter`.
- Produces: `extension _ViewerPopOut on _MediaViewerPageState { Widget _reportToPopOut(MediaItem item, {required int? momentSeconds, required int profileLength, required Widget child}) }`, which builds `PopOutMediaReporter(diveId: item.diveId, momentSeconds: momentSeconds, maxSeconds: profileLength > 0 ? profileLength : null, playback: item.isVideo ? _videoControllers[item.id] : null, position: () => _videoControllers[item.id]?.value.position ?? Duration.zero, child: child)`.

In `build`, the `colorAdjustLayout` child becomes `_reportToPopOut(currentItem, momentSeconds: positioned ? enrichment.elapsedSeconds : null, profileLength: profileLength, child: hoverViewer)`.

- [ ] **Step 1: Write the failing test**, reusing the harness of an existing viewer test (`media_viewer_page_test.dart`'s pump and media fixtures) with `popOutAvailableProvider` true and the recording fake host from Task 2 (move that fake to `test/helpers/fake_pop_out_windows.dart` as `RecordingPopOutHost` so both tests share it):
  - `the viewer reports a synced photo's dive and moment, and ends on close`: open the viewer on a photo of dive `d1` synced at 600 s. Expect `show:d1:600`; pop the route, pump: last call `end`.
- [ ] **Step 2: Run** `flutter test test/features/media/presentation/pages/media_viewer_pop_out_test.dart`. Expected: FAIL (no calls).
- [ ] **Step 3: Implement** the part file and the three page edits.
- [ ] **Step 4: Run** the new test plus `test/features/media/presentation/pages/media_viewer_page_test.dart` and `test/features/pop_out/presentation/pop_out_media_reporter_test.dart`. Expected: all PASS.
- [ ] **Step 5:** `dart format .`, `flutter analyze` (no issues), then commit `feat(media): track the shown photo or video in the profile pop-out (#5339)` (stage the four files by path).

## Changes during the build

The shipped code differs from the tasks above in three ways, each settled
during the build or its whole-branch review:

- **Sessions belong to a reporter.** The host's methods are
  `showMediaMoment(Object owner, String? diveId, int? seconds)` and
  `endMediaMoment(Object owner, {required bool restore})`. A report from a
  new owner (a viewer opened over another, or a reporter rebuilt in its
  place) takes the session over and keeps the dive to put back; an end from
  an owner that no longer holds the session does nothing. Without this, a
  closing viewer's end, which runs after the next page's report, cancelled
  that page's session (Go to dive, a viewer over a viewer, the colour panel).
- **A covered viewer pauses rather than ends.** Sheets, menus, a dive's page
  or another viewer over it stop its reports; uncovered, it reports again.
  At dispose it ends its session, and asks for the earlier dive back
  (`restore`) only if its route was the top one then, that is, it closed
  rather than being removed from under another page.
- **The session survives a pop-out close.** `_closed()` leaves it, so the
  main window's earlier dive is still put back when the viewer closes.
