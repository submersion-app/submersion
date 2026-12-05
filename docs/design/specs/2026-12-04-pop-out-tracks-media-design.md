# Profile pop-out tracks the media viewer

Status: design approved in conversation, 2026-12-04. Target release v1.8.8.
Builds on the desktop profile pop-out
([2026-11-27-desktop-profile-pop-out-design.md](2026-11-27-desktop-profile-pop-out-design.md)).

## Why

With the profile popped out to a second monitor, the diver watches a dive
video (or pages through photos) in the main window's media viewer and wants
the popped-out profile to show where on the dive that moment is. Today the
viewer's own corner mini profile follows a playing clip (#5143), but nothing
reaches the pop-out, so it stands still.

## Goals

- While the media viewer shows a video, the pop-out's cursor follows the
  clip's moment on the dive: the clip's synced start plus its playback
  position, stepping once a second (as the corner mini profile does).
- While it shows a photo synced to the dive, the cursor sits on the moment
  the photo was taken.
- A following pop-out switches to the dive of the item shown, so tracking
  works whatever gallery the viewer was opened from (dive, trip, buddy,
  species, search).
- A pinned pop-out keeps its dive and tracks only items from that dive.

## Non-goals

- Seeking the video from the pop-out. Scrubbing the pop-out while the viewer
  is open moves only the pop-out's cursor; the next playback second puts it
  back.
- Moving the main window's own (hidden) detail chart cursor or the cards that
  follow it.
- The site media viewer (`SiteMediaViewerPage`): site media has no dive, and
  it shows a video's poster, not a player.
- Phones, tablets and web: there is no pop-out there.

## Anti-goals

- The pop-out left on the viewer's dive, or with a stale cursor, after the
  viewer closes.
- A cursor that floods the channel or jitters: one position per playback
  second at most, coalesced as scrubbing already is.
- Any change to what the pop-out shows when the viewer is never opened.

## Behaviour (as decided)

| Viewer shows | Following pop-out | Pinned pop-out |
| --- | --- | --- |
| Video synced to its dive | Switches to that dive; cursor follows the clip, also while paused or scrubbed | Tracks only if the video is from the pinned dive |
| Photo synced to its dive | Switches to that dive; cursor on the photo's moment | Same rule |
| Item linked to a dive, not synced (no moment, or outside the dive window) | Switches to that dive; cursor cleared | Cursor cleared if it is the pinned dive |
| Item with no dive | Dive unchanged; an earlier item's moment cleared (the main window's own cursor stays) | Unchanged |

- Paging to another item replaces the dive and the cursor with that item's.
- Closing the viewer clears the cursor and puts back the dive the main window
  showed before the viewer opened (a dive detail page beneath also reports
  its dive again when uncovered, as it already does).
- While something covers the viewer (an info sheet, a menu, a dive's page
  opened with Go to dive, another viewer), it pauses: the pop-out keeps what
  it shows, or follows the page on top. Uncovered, the viewer reports again.
  A viewer opened over another takes over the session and keeps the dive to
  put back. A viewer removed from under another page (not closed by the
  diver) puts nothing back, so that page's own dive stays shown.
- "Synced" is the viewer's existing test: the item's enrichment lies within
  the dive window (`enrichment.isWithinDiveWindow`), and the moment is
  `enrichment.elapsedSeconds`.

## Approaches

1. **The viewer reports through the main window's existing pop-out link
   (chosen).** A reporter inside the media viewer sets
   `mainWindowDiveIdProvider` to the shown item's dive (sent as the existing
   `showDive` message) and sends the moment through `PopOutHost`'s cursor
   path (echo gate and coalescer included). On close it clears the cursor and
   restores the dive it replaced. The pop-out's follow state already ignores
   `showDive` while pinned. One change on its side (from review): it keeps
   the latest cursor for a dive it is not showing instead of dropping it, so
   unpinning, or following back to that dive, shows the main window's
   position, and a clear sent just after a switch is not lost.
2. **Move the main window's shared cursor** (`profileTrackingIndexProvider`),
   as thumbnail hover does (#4524), and let `PopOutCursorBridge` forward it.
   Rejected: that bridge exists only beside a dive detail chart for that
   dive, so from a trip, buddy or species gallery nothing would reach the
   pop-out, and the hidden detail chart would redraw every second.
3. **A new "media moment" message**, kept by the pop-out as a temporary layer
   over the dive it follows (shown = pinned, else media, else followed).
   Rejected for now: a new message type and state on both sides for the same
   behaviour (1) gets from messages that already exist.

## Constraints

- `media_viewer_page.dart` is at the file-size guard (814 lines). The
  reporter lives in its own file under `lib/features/pop_out/presentation/`
  and the page gains at most a few lines to mount it; anything more moves out
  of the page first.
- Does nothing when the pop-out is unavailable (`popOutAvailableProvider`) or
  closed (`PopOutHost.sendCursor` already returns early when closed).
- The dive-seconds unit is the one the windows already share; no unit
  conversions are involved.

## Left to the builder

- The reporter's shape (a widget wrapping the viewer body, fed the current
  item's dive id, its moment, and the video controller's listenable when the
  item is a video) and how it reads the playback second (the corner mini
  profile's `photoElapsedSeconds + position ~/ 1000`).
- Whether the restore on close lives in the reporter's dispose or in a host
  method (`PopOutHost`) that takes and releases the shown dive.
- Tests: the reporter's dive and cursor writes (photo, video ticking, paging,
  no dive, unsynced, close restores) as widget tests with a fake host or
  channel; the host's new method(s) as unit tests.
