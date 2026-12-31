# Dive Day mode: Design

**Date:** 2026-12-22
**Status:** Approved
**Release:** v1.8.9
**Issue:** #6052
**Feature area:** `lib/features/dive_day/` (new), `lib/features/gps_log/`,
`lib/features/dive_log/`

## Why

On the day a diver is actually diving, the phone is used with wet or gloved
hands, in sunlight, on a moving boat, for a few seconds at a time. The app can
already capture what matters on that day: the GPS logger records a track
(discussion #289), and "Entered water" and "Surfaced" turn a pair of taps into
a draft dive with its entry and exit positions (issue #637). But those
controls are ordinary-sized buttons on the Tracks page, and what the diver
saw (visibility, current, swell, how good the dive was) can only be entered in
the full dive editor, with small fields and a keyboard. So positions get
captured only by divers who know where to look, and conditions get entered
days later from memory, or never.

Dive Day mode is one full-screen page for that day: one big button for the
next thing to do, and a few one-tap questions straight after each dive.

## Goals

- A diver can run a whole dive day from one screen, with one obvious big
  button at each moment: start the day, entered water, surfaced, end the day.
- Entry and exit positions are captured for every dive of the day, with no
  step the diver has to remember.
- Straight after surfacing, the diver records visibility, current, swell, a
  star rating and an optional note in a few taps, with no keyboard needed for
  the first four.
- The current position can be saved as a new dive site from the same screen.
- The page always agrees with the rest of the app: a mark made from the lock
  screen, the Tracks page or another device shows here as if made here.

## Non-goals

- No watch app, no voice-driven debrief, no team or expedition view. The
  roadmap ideas named beside this one (Wet-Hands Debrief, the Watch
  companion, Expedition Mission Control) are separate work.
- No pre-dive checklists inside the flow. The checklist runner stays where it
  is.
- No undo for a mis-tapped mark. A wrong "Entered water" or "Surfaced" is
  corrected on the dive page, as today.
- No deco, no-fly or tissue information on the surface interval. It shows
  elapsed time only; the Surface Interval tool is unchanged.
- No current direction, entry method, weather or water type in the debrief.
  Weather and tide are already filled for drafts automatically.
- No change to the Home Quick Actions card. It is sized for exactly six
  buttons on touch platforms and was restored to look like the original
  (issue #5003).
- No change to what a tap on the red recording strip does: it still opens
  Tracks.
- Nothing new is stored: no table, no column, no sync change, no preference.

## Anti-goals

- A mark lost or doubled because this page and the lock screen disagree about
  whether a dive is open.
- A flat battery because the page held the screen on while the phone sat in a
  dry bag during the dive.
- A debrief answer replacing something the diver already entered without the
  diver tapping a different answer.
- Any change in how the GPS recording card on Tracks behaves.

## Constraints

- Offered only in the installed iOS and Android apps: where
  `canRecordGpsTracks` is true and the app is not running in a browser
  (`DeviceCapabilities.isBrowser`). A phone browser passes the first test but
  cannot record in the background and has no lock screen actions, so it is
  left out. On a desktop app the entry points are absent and the route leads
  to Tracks. In a browser the route opens the "not available in a browser"
  page, as `docs/developer/web.md` ("Platform seams") sets out.
- Every length is shown in the active diver's units through
  `unitFormatterProvider`.
- Dive times follow the wall-clock-flagged-UTC convention; use the existing
  helpers (`asWallClockUtc`), never raw `DateTime.now()` arithmetic against a
  dive time.
- Styling follows `docs/developer/ui-conventions.md`: theme roles, the
  `Spacing` and `Radii` scales, named constants for the deliberately large
  sizes, status never by colour alone.
- Works for the whole range of divers: one dive in the day or eight, a short
  or long site name, phone and tablet width, portrait and landscape, and text
  scaled to 200% without clipping.

## Approaches

Three ways of building it were weighed.

**A. A Dive Day page over what exists (chosen).** A new `dive_day` feature
whose current step is worked out from state the app already keeps: whether the
recorder is running, whether a draft is open, and today's dives. No new
storage. It fits a point release, and because it holds no state of its own it
cannot drift out of step with the lock screen, the Tracks page or a synced
device.

**B. A stored "dive day" record.** A new synced table tying together the
track, the day's dives and day-level notes. It would give a history of dive
days and something for a future expedition view to build on. It costs a
schema migration and sync work, and it guesses at the needs of a feature that
has not been designed.

**C. A larger version of the GPS recording card.** The cheapest. It has no
guided steps and nowhere to put the debrief, so it meets only half the idea.

The maintainer picked A.

## Design

### The page and its steps

One page at its own route, inside the app shell like any other page, with
an app bar titled "Dive day" and a back button that returns to wherever it
was opened from. The navigation bar and the red recording strip show under
it.

(The first design put the page outside the shell, to hide both. Built that
way it could not open a dive, the dive computers or the new-site page: each
lives in the shell, and go_router cannot push a shell page from a page
outside the shell. The maintainer chose the shell page over hiding the
shell's bar and strip on this route, which remains possible later.) Under the app bar, a
status line shows the recording state as an icon and words (recording with
its point count, waiting for a fix, or not recording).

The page shows exactly one step. The step is a pure function of existing
state, evaluated in this order:

| Step | When | Primary button | Also shown |
| --- | --- | --- | --- |
| In the water | A draft is open on this device (`markingDraftProvider`) | **Surfaced** | Elapsed time since entry, the entry time |
| Debrief | Not in the water, and a debrief is open (see below) | The current question's tiles | Progress, Back, Skip, Close |
| Between dives | Not in the water, the recorder is running | **Entered water** | Time since the last surfacing today, today's dives, **Save this spot as a site**, **End dive day** |
| Ready | None of the above | **Start dive day** | A smaller **Entered water**, today's dives and their summary if there are any |

Because the open draft comes first, a dive entered yesterday and still open
shows as In the water, and a tap from the lock screen moves the page to the
matching step without any code of its own. An "Entered water" from the lock
screen while a debrief is open closes the debrief; what was already tapped is
saved.

**Start dive day** runs the recording card's start flow: location service
check, permission request, then the recorder. If location is off or denied,
the page stays on Ready and shows a lasting inline notice saying dives will
be marked without positions. The smaller Entered water on Ready makes a
time-only draft in that case, exactly as the recording card does today (it
tries to start the recording first, and makes the draft either way).

**Entered water** and **Surfaced** call `DiveMarkService`, the single queue
the Tracks buttons and the lock screen already share. Entered water needs a
current diver; with none, the button is disabled and a line says to choose a
diver. Surfaced closes the open draft whoever's it is.

**End dive day** runs the recording card's stop flow, including its question
about a dive still open, then leaves the page on Ready with the day's summary.

The start, enter-water and stop flows are private to `GpsRecordCard` today.
They move to one shared place in `gps_log` that both the card and this page
call. The card's behaviour does not change.

### Debrief

Five questions, one per screen, in this order:

| # | Question | Answers | Written to |
| --- | --- | --- | --- |
| 1 | Visibility | Poor, Moderate, Good, Excellent | The band's metre range, the same write `diveVisibilityField` makes for a range |
| 2 | Current | None, Light, Moderate, Strong | `currentStrength` |
| 3 | Swell | The four `SwellBand` values | The band's metre range, through `StoredSwell` |
| 4 | Rating | 1 to 5 stars | `rating` |
| 5 | Note | Free text, optional | `notes` |

- Visibility tiles take their distances from the scale the dive's visibility
  reads on everywhere else: `effectiveVisibilityScale`, which is the dive's
  trip's scale when it has one, else the diver's scale for the dive's water
  type, else for its site's. The dive editor's visibility row resolves it the
  same way, so a tile writes the metres the editor's chip would. Swell tiles
  come from `SwellBand`. Both are captioned in the diver's depth unit.
- A tap saves that answer at once and moves to the next question. Each answer
  is its own write, so nothing tapped is lost if the phone is locked or the
  app is closed part-way.
- A question the dive already has an answer for shows that answer selected.
  When the stored value is not one of the tiles (a precise distance typed in
  the editor), the tile for the band it falls in is shown selected. Tapping
  the selected tile moves on without writing; only a tap on a different tile
  replaces the stored value.
- The note is added, never edited: the box starts empty, and Done appends
  what was typed to the dive's notes as a new paragraph. Dive notes are
  Markdown and can hold annotation links that the dive editor protects; a
  plain box that only appends cannot break one. When the dive already has
  notes, a line says the text will be added to them. The box has a large
  Done button; the keyboard's own dictation is the only voice input.
- Back returns to the previous question, and on the first question closes
  the debrief. Skip moves on without writing. Close, always in view, leaves
  the debrief for the step beneath it, as does the system back gesture. Done
  on the last question, or Skip on it, ends the debrief.
- Each answer is written with `DiveEditSaveService.save`, so it appears in
  History like any other edit, and the dive list is refreshed as the dive
  page refreshes it.
- The diver's "after editing" rules (issue #4411) are captured when the
  debrief opens and run once when it closes, if any answer was written. They
  do not run after each answer.
- The debrief does not change the remembered visibility or swell input mode.
  That is a preference of the editor's.

**When a debrief opens by itself.** In two cases only:

- Surfaced is tapped on this page. The dive just closed is always offered
  its debrief, whatever day it was entered on.
- The page is opened, nobody is in the water, and the most recently surfaced
  of the day's dives is still a draft (made by the marks, not yet filled by
  a download) with none of the four tap answers. This covers a Surfaced
  tapped on the lock screen.

Only that one dive is ever opened this way. Earlier dives of the day, and
dives that were downloaded or logged by hand, are never opened
automatically. The optional note does not count toward this test, so a plan
that became the draft and kept its notes is still offered.

Each dive is opened this way at most once per app session; the set of dives
already offered is held in memory only. After that, and for any of the day's
dives at any time, the debrief is reached from the list. A restart may offer
it once more for a dive that still has no tap answers; that is accepted.

### Today's dives

A list under the primary button on Between dives and Ready: the current
diver's dives whose entry or exit falls on today's wall-clock date, drafts
and logged dives alike, excluding plans not yet dived, oldest first,
labelled "Dive 1" to "Dive n" for the day. Counting the exit keeps a dive
that crossed midnight, or one left open from the day before and surfaced
today, on the list and within reach of its debrief.

Each row shows the entry time, the duration once surfaced, whether an entry
position was captured (an icon and a word), and the debrief progress ("3 of
5"). Tapping a row opens that dive's debrief. A trailing button opens the
dive page.

The list scrolls; the primary button stays in view above it however many
dives there are. With no dives yet, the list is absent rather than an empty
state.

On Ready with at least one dive today, a summary sits above the list: the
number of dives, how many have positions, and how many still wait for a dive
computer download, with a button to the dive computer download where the
device supports it.

### Save this spot as a site

Opens the existing new-site page seeded with the current position. The
position is the freshest fix available: the recording's last real fix when it
is recent, otherwise a one-shot fix from `LocationService`. The recorder does
not expose that fix today (`GpsRecorderState` has no coordinates, and its
`lastFixAt` is refreshed by keepalive points that repeat an old position), so
`GpsTrackRecorder` gains a public read of its last real position and when it
arrived. The recording buffer's last point is not a substitute, for the same
keepalive reason. With no fix to be had, a message says so and nothing
opens. The new site is not linked to any
dive by this page; the app's existing site matching proposes it.

### Size, touch and screen

- The primary button is a full-width block tall enough to hit without aiming,
  at least a quarter of a phone's screen height in portrait. Secondary
  buttons and debrief tiles are large too, well above the platform minimum
  touch size. The exact sizes are named constants beside the widgets.
- Every primary tap gives haptic feedback.
- At tablet width and in landscape the content keeps a maximum width and is
  centred; in landscape on a phone the page scrolls rather than shrinking the
  buttons.
- The screen is kept on (`ScreenAwake`) only while this page is showing, the
  step is Between dives or Debrief, and the page was touched in the last
  five minutes. A touch takes the hold again. It is never held during In the
  water or on Ready, and is released when the page is left. The time limit
  covers a diver who goes in without tapping Entered water: the page would
  otherwise sit on Between dives with the screen on for the whole dive.

### Getting there

- **Tracks:** the GPS recording card gains an "Open dive day" button, shown
  whether or not a recording is running.
- **Add dive sheet:** a "Dive day" row beside Log manually, Plan and Import
  from computer, on devices that can record. This is how Home and the dive
  list reach it.

### Strings and documentation

- Every new string goes in `app_en.arb` under a `diveDay_` prefix, with
  translations added to the other ARB files in the same change, as feature
  work does today.
- A short user guide page, `docs/user/how-to-dive-day.md`, linked from
  `how-to-guides.md` and `_sidebar.md`, with a pointer from
  `how-to-gps-track-logging.md`.

## Testing

- The step function: every row of the step table, the ordering between them,
  and a dive open from the day before.
- The debrief model: which dive opens by itself and that it does so once,
  progress counts, each answer's write, the visibility scale of a dive on a
  trip with its own scale, a stored precise value shown under its band and
  left untouched, the note appended to existing notes, and the after-edit
  rules run once on close and not at all when nothing was written.
- Today's dives: the day boundary on wall-clock dates, a dive across
  midnight, plans excluded, drafts and logged dives included, ordering and
  numbering.
- Widgets: each step at phone and tablet width, portrait and landscape, one
  dive and eight, text at 200%, no current diver, and location denied.
- The recording card still behaves as before after its flows are shared.
- `ScreenAwake` is acquired and released on the right steps, after five
  minutes without a touch and on leaving, using its test seam, and left as it
  was found.
- The entry points and the route on a desktop app and in a browser.

## Left to the builder

- The file layout inside `lib/features/dive_day/`, within the project's
  layering and file-size rules.
- The route path and its location constant, following
  `docs/developer/navigation.md`.
- Icons, the exact button and tile sizes, and how "recent" a recorder fix
  must be before a one-shot fix is preferred.
- Which existing query supplies today's dives.
- How the debrief screens animate between questions.
