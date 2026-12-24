# Surface interval and no-fly time outside the app: design

Issue: #5255. Release: v1.8.9. Size: a project (new iOS extension target, a
Swift bridge, the Dart logic behind it, strings in 12 languages).

## Intent

After a dive, the two numbers a diver checks most are the surface interval and
the time left before flying. Submersion knows both, but reading them means
opening the app. This puts them on the iPhone and iPad Lock Screen and Home
Screen, in the Dynamic Island and in the Apple Watch Smart Stack.

**Goals**

- A widget that carries the whole no-fly window (12 to 48 h, by preset) and the
  surface interval for up to 48 h.
- An opt-in Live Activity for the first hours after a dive.
- Both numbers tick on their own, without the app running.
- No-fly time that never comes out too short after a flight across time zones,
  here and on the screens that already show it.

**Not in this change**

- Android and macOS widgets, a watchOS app or watch-face complications.
- Push-to-start or scheduled Live Activities. Restarting without the app open
  needs a server or an alert at an arbitrary hour.
- The flight window for a booked trip, tissue loading, CNS and OTU.
- The guideline intervals and how dives are classified, which stay as they are.
- The same time-zone shift on the oxygen and tissue page, which reads the last
  dive's end by another path (`effectiveExitInstant`) and also counts by calendar
  day. After a flight, its time since the last dive can differ from the widget's
  until it is fixed too.

**What would make it a failure**

- Showing less no-fly time than the no-fly page, or showing none when there is
  a restriction.
- Anything that reads as clearance to fly.
- A Live Activity nobody asked for, or one that returns after being swiped away.

## Approaches

| Approach | Trade-off |
| --- | --- |
| **Own Swift bridge (picked)** | One handler beside the existing ones in `ios/Runner`, one typed payload, full control of start, update and end. More Swift to write. |
| `home_widget` and `live_activities` packages | Less hand-over code and a start on Android, but two dependencies, untyped key and value data, and only the rules the plugins expose. The Swift views are still ours to write. |
| Widget reads the dive database | No hand-over at all, but it repeats the no-fly rules and the dive query in Swift, where they can drift. Ruled out. |

## Decided by the maintainer

- The Live Activity is **opt-in**: a switch beside the no-fly preset, off by
  default. The widget needs no switch, because adding it is the choice.
- **Own Swift bridge**, no new packages.
- **Layout B**: both numbers have equal size and weight everywhere they fit.
- **The time-zone fix below is part of this change.**

Everything below is a proposal by the author of this document.

## What it looks like

Live Activity on the Lock Screen, and the medium widget:

```
 Surface interval        No-fly
 2:14:28                 21:45:32
 Since Wed 14:20         Until Thu 14:20
 24 h guideline, decompression dive
```

Dynamic Island, compact, and the watch Smart Stack:

```
 (clock) 2:14:28   [camera]   21:45:32 (plane)
```

| Place | Content |
| --- | --- |
| Home Screen, small | Both numbers, stacked, with labels |
| Home Screen, medium | The four lines above |
| Lock Screen, rectangular | Two rows: `SI 2:14:28`, `No-fly 21:45:32` |
| Lock Screen, circular | One number: no-fly, then surface interval once the window ends |
| Lock Screen, inline | The same one number, with its icon |
| Dynamic Island, expanded | As the Live Activity |
| Dynamic Island, minimal | The no-fly icon and time |

Every number is `h:mm:ss`. Without the seconds iOS spells a running time out
("1 hour, 2 minutes"), which is too long for the Dynamic Island.
In the first hour iOS leaves the hours out (`4:15`), as its own timers do; the
stopwatch format of iOS 18 does too. The ticking seconds tell it from 4 h 15 min,
and so does the "Since" line where there is one.

A label that does not fit whole in the Lock Screen rectangle or on the watch
gives way to its short form, then to its icon alone, never to a cut-off word;
VoiceOver always reads the full label. Text grows with the diver's text size up
to the largest at which every language still fits.

**States**

| State | Shows |
| --- | --- |
| In the no-fly window | Both numbers |
| Window over, last dive under 48 h ago | Surface interval, and "No flying restriction" |
| Last dive 48 h ago or more, or none | "No recent dives". iOS cannot hide a widget the diver has placed |
| A draft still in the water | "Dive in progress", no numbers |
| That draft 6 h after its entry | "Did you surface? Open Submersion". 6 h is when the app already asks (`kStaleOpenDraftAfter`) |
| App never opened since the widget was added | "Open Submersion to start" |

- "No flying restriction" is the no-fly page's wording and replaces the issue's
  "OK to fly": the app reports a guideline and clears nobody to fly.
- No diver name, site or depth: this shows on a locked phone.
- Tapping opens the no-fly page, which carries the full "not a substitute for
  your dive computer" text. App Lock still applies first.
- Clock times use the diver's 12 h or 24 h setting and the phone's time zone. The
  two timers count from instants, so they are right in any zone. The "Since" and
  "Until" line may keep the old zone until iOS next redraws the widget, at the
  latest when the app is opened.

## How it works

```
 dives, active diver, preset, language
              |
   surfaceStatusProvider (Dart)        what is true now
              |
   SurfaceStatusCoordinator (Dart)     what to publish, start, update, end
              |
   app.submersion/surface_status       method channel
              |
   SurfaceStatusHandler.swift (Runner)
        |                    |
   App Group file        ActivityKit
        |                    |
   widget timeline       Live Activity
        \____ SurfaceWidgets extension ____/
```

### The time-zone fix

A dive's end is stored as clock digits with no zone. `activeNoFlyStatus` reads
them in the phone's current zone, so a flight moves the result: a dive ending at
14:20 in Cancun loses 6 h of its no-fly time when the phone reaches Berlin. Flying
west adds time or, if the shift is larger than the time since surfacing, puts the
dive in the future and drops the restriction.

- Read the digits twice: in the zone of the dive's entry position (else its
  site), and in the phone's zone. The later reading counts, unless the phone's is
  still to come. With no position there is only the phone's. A stored 0,0 (or a
  pair off the globe) is no position.
- Decided by the maintainer after review, in place of the site's zone alone. That
  one ended a restriction early in two cases: a dive timed by a phone that was on
  another zone's time (a liveaboard with no signal), and a position that resolves
  to the country across the water (Jackson Reef, Egypt, to Saudi time).
- **The price.** After a flight west the phone's reading is the later one, so the
  restriction runs long by the difference between the zones, as it did before.
- **Known limit.** The phone's reading uses the zone it is in now, not the one it
  was in during the dive. A dive timed on home time is right until the phone
  changes to local time; from then on it ends early, as it did before. So does a
  dive from Apple Health, stored on the clock the phone had at the import.
- The Live Activity tells one dive from the next by the site's reading alone, so
  landing in the west does not bring back one that was swiped away.
  `DiveWorkoutMapper` already does this for Apple Health, with
  `SiteTimeZone`.
- The fix sits in `activeNoFlyStatus`, so the no-fly page, the home screen, the
  trip flight check and the widget all get it and agree.
- The query pads its cut-off by a day, enough for one zone's offset from UTC but
  not for the difference between two zones (up to 26 h). It is padded further; the
  exact 48 h lookback still applies afterwards.
- A draft still in the water ends at the true "now", whatever its zone.
- A dive that seems to end up to 26 h from now still counts, from the end it
  recorded: its computer ran fast or was on another zone's time. Leaving it out
  showed no restriction at all. This holds on the no-fly page too.
- **Known limit.** A dive with no position still shifts, as it does today.

### Dart

- **`surfaceStatusProvider`** gives the active diver's last dive end, no-fly
  deadline, category and interval, as true UTC instants. It uses the same dive
  query, classifier and preset as `noFlyStatusProvider`, and re-runs on the same
  triggers: any dive write (a sync pull included), a diver switch, a preset
  change. It differs in keeping the last dive's end after the no-fly window
  closes, and in reporting an open draft.
- The query already ends an open draft at "now". That is right for the no-fly
  deadline and wrong for a surface interval, so the query also reports whether a
  dive is still in the water.
- **`SurfaceStatusCoordinator`** listens from the app root on iOS, and re-checks
  on launch and on resume. It never publishes from an unknown state: while the
  provider loads or fails, while there is no active diver yet, or unless
  `awaitCurrentDiverSettings` says the diver's settings loaded (after a failed
  load the default preset stands in, which could show a shorter window), what is
  already on screen stays. So it does in demo mode, whose dives are not the
  diver's.
- **The decision is a pure function**: the current status, the switch, what the
  system reports about the activity and what we remember in, one action out
  (start, update, end, nothing).

### The payload

Last dive end, no-fly deadline, category, interval in hours, state, the 12 h or
24 h setting, language and text direction, and the labels already translated.

The labels come from the app's own ARB files, which departs from the issue. The
app has these words in 12 languages and its own language setting; a second set
in Swift would drift and ignore that setting. Only what iOS shows before the app
has run (the widget's gallery name and description, and "Open Submersion to
start") goes in a String Catalog, in the same 12 languages.

### Swift

- A widget extension, `SurfaceWidgets` (`app.submersion.SurfaceWidgets`), holding
  the widget and the Live Activity. It requires iOS 16.2; the app's own floor
  stays at 15.0, and older phones are simply not offered either.
- The payload struct and the activity attributes are one source file, compiled
  into both targets.
- App Group `group.app.submersion` on Runner and the extension.
- The timeline has an entry for now, one at the no-fly deadline and one 48 h
  after the last dive; with a draft in the water, one for now and one 6 h after
  its entry. Timer text does the ticking in between.
- `supplementalActivityFamilies` gives the watch its own small layout on iOS 18.
- If the App Group is missing, publishing fails, is logged once, and the app
  carries on.

## Live Activity rules

iOS ends an activity after 8 hours and clears it from the Lock Screen up to
4 hours later.

| Moment | What happens |
| --- | --- |
| Switch on, no-fly window open, app in front | Start, if none is running and this dive was not dismissed |
| Dive saved, edited, deleted, downloaded or synced | Update in place, also with the app in the background. A draft counts as a deco dive, so its countdown may shorten once the computer is downloaded |
| A new dive ends | Start, or update the running one with the new numbers |
| Entered water | End at once |
| No-fly deadline passes | The stale date is set to the deadline, so it changes to "No flying restriction" without the app |
| Window closed, seen when the app is next open | End at once |
| Switch off, or a switch to a diver with no window | End at once |
| iOS ended it, window still open, app opened | Start a new one |
| The diver swiped it away | Stays away until the next dive |
| Live Activities turned off in iOS Settings, seen when the app is open | iOS removes it. No swipe: it starts again once they are on |

- "The next dive" is a last dive end more than 10 minutes later than the
  dismissed one, so a download that nudges the end time does not bring it back.
- **Known limit.** iOS does not tell a closed app why an activity went away. One
  that is gone less than 8 hours after it started was swiped; one gone later is
  taken as ended by iOS. A diver who swipes it away and does not open the app
  until more than 8 hours after it started may therefore see it once more.
- Turning the switch on starts one straight away if the window is open, and
  forgets any earlier dismissal.

## The switch

"Live Activity after a dive", under the no-fly preset on the safety settings
page. It is kept on this device, not synced, because it describes this phone's
Lock Screen. It appears on iPhone with iOS 16.2 or later and iPad with iPadOS 17
or later, the first with Live Activities. If Live
Activities are off for Submersion in iOS Settings, the row says so.

## Testing

- **Dart unit tests:** the status (open draft, window over, 48 h edge, diver
  switch, DST and zones east and west of UTC), every row of the rules table, and
  the never-publish cases.
- **Time-zone tests:** a phone on another zone's time during the dive; the phone
  moving east and west after a dive with an entry
  position, with only a site, and with neither; and across the date line.
- **Agreement test:** for the same dives, the published deadline equals
  `noFlyStatusProvider`'s.
- **Widget tests:** the switch on iOS, hidden elsewhere, and its "off in iOS
  Settings" text.
- **RunnerTests (Swift):** payload decoding, timeline entries, channel arguments.
- **Simulator:** each widget size, the Live Activity, the Dynamic Island, light
  and dark, long German and right-to-left Arabic labels, 12 h and 24 h clocks.
- **Needs real hardware:** the watch Smart Stack and the 8-hour cut-off.

## Constraints

- **Signing blocks the merge.** Every merge to main builds and signs a beta for
  TestFlight, so the bundle ID `app.submersion.SurfaceWidgets` and the App Group
  must be in the Developer portal, with the group assigned to both app IDs,
  before this merges. Automatic signing may not create them.
- The extension's version and build number must match the app's.
- The extension must be embedded before Flutter's "Thin Binary" phase, or Xcode
  reports a dependency cycle.

## Left to the builder

File layout, class and channel method names, exact fonts and spacing within
layout B, how the project file is edited, and the storage format of the
remembered activity state.
