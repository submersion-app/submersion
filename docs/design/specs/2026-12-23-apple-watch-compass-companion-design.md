# Apple Watch compass companion

Issues #637 (Apple Watch app) and #5686 (shore compass bearing). Release
v1.8.9. This is part 2 of the watch program, the first watch release; the
approach (Apple Watch first, in stages) was chosen in chat on 2026-12-23.
Details marked "my call" were settled by the designer and are open to
review.

## Why

A diver at the site wants three things from the wrist, none of which should
need the phone out of its dry bag:

1. The surface interval and the no-fly time, at a glance, between dives.
2. To mark "Entered water" and "Surfaced", so the logbook holds the dive's
   times and places before the computer is downloaded. The phone can do this
   today (#4370), but only when it is in the diver's hand and recording a
   track. The watch has its own GPS and is already on the wrist.
3. A compass: which way to the entry point, the mooring or the shore while on
   the surface, and a heading to hold (and its return heading) underwater.

A fourth use came out of the design conversation: the watch's compass and
motion sensors, recorded through the dive and later combined with the dive
computer's depth and time, can give an estimated 3D swim path for the many
computers that record no heading. The phone already draws such a path when a
computer does record headings (`DeadReckoningService`). This part only records;
part 4 reconstructs.

## The program (replaces parts 2 to 5 in the #4370 spec)

The #4370 spec ordered the watch work as: marks and water detection, then
notes, nearby site and bearing, then complications, then Wear OS. That order
was re-evaluated on 2026-12-23. The compass and surface interval move into
the first watch release, because they are what was asked for and the marks
are needed anyway to give the compass an entry point.

1. Phone side: drafts, Health import, heart rate. Done (#4370).
2. **Apple Watch app: surface interval, marks, compass, recording. This
   document.**
3. Logging during the dive (#6244): event markers, then a prepared dive
   chosen at entry with manual cylinder pressures, then planned checklists.
   Added on 2026-12-29 and placed here by the maintainer; see "Part 3" below.
   It starts once the in-water check has passed.
4. Path reconstruction on the phone from the watch's recordings, drawn through
   the existing 3D view. Adds phone storage for recordings.
5. Wear OS app, with Health Connect so the heart rate, recovery and sleep
   features reach Android.
6. Watch-face complications, Smart Stack and tiles, designed together with
   #5255 (Lock Screen widget and Live Activity). #5255 landed as #6107 while
   this change was open: the phone's Live Activity already puts the surface
   interval and no-fly time on a paired watch's Smart Stack, from the phone's
   own figures. What is left for this part is what only the watch app can
   give (a complication that opens it, its own marks counted before the phone
   has them), and making sure the two never show different numbers.

Dropped from the old plan for now: notes typed on the watch after the dive.
Part 3's markers take their place: a moment is stamped on the watch and its
words are written on the phone. Deferred: detecting the water automatically
(see Constraints).

Each later part gets its own design pass and its own issue (my call). This
change closes #637, whose requests (GPS entry and exit, entry and exit times,
a dive created automatically, a later download filling it) are all met once
the watch can make the marks, and #5686.

## Goals

### 1. Bearing to shore on a dive site (#5686)

- A new optional value on a dive site: the compass bearing from the water
  back to shore, in whole degrees 0 to 359.
- **It is a magnetic bearing** (my call): the number a diver reads off a
  compass, so it can be set on a console compass as written. The column
  comment and the field's helper text both say so. The app has no declination
  code today and this adds none.
- **A site column, not a site feature** (my call). Site features
  (`site_features`: entry, exit, mooring, wreck and so on) already carry an
  optional bearing, but a feature is a point on the map and its bearing means
  current direction or wreck orientation. The shore bearing belongs to the
  site as a whole and needs no point.
- Edited and shown in the site's Access card, beside the entry and exit
  methods. The card shows when a bearing is set even if nothing else in it is
  (`DiveSite.hasAccessInfo`).
- Input accepts 0 to 360 and stores the value modulo 360, as the site feature
  sheet does. Shown as degrees with the eight-point cardinal ("275° W").
  `formatBearing` in `lib/core/utils/geo_math.dart` has English cardinals;
  the cardinals shown here are localised (my call).
- It travels wherever the other plain site values travel: sync, the conflict
  dialog, the shared site library, UDDF and CSV export and import, site merge,
  the table view and table editor, and agent access. Commit fec0088a1c6
  (#5099, schema v388) is the template that touched every one of these, and
  `altitude` is the numeric field to copy.
- No backfill. Existing sites keep an empty bearing.

### 2. The watch app

A native watchOS app (SwiftUI), embedded in the iOS app and installed with it.
Flutter cannot run on watchOS. It works with the phone out of reach: it keeps
the last data the phone sent and queues what it has to send back.

**Whose watch it is** (my call, following the Apple Health switches from
#4370). A watch belongs to one person, while the app can hold several divers.
The link is turned on in the phone's settings, is stored on the device (not
synced), and is bound to the diver who turned it on; the section shows
"For: <diver name>". Marks from the watch always go to that diver, whoever is
active on the phone, and the watch shows that diver's surface interval,
no-fly time, units and sites.

#### 2a. Between dives

The first screen.

- **Surface interval**, counting up from the last surfacing. While a dive is
  open it shows "In the water" and the time since entry instead.
- **No-fly time**, counting down to the deadline, then "OK to fly". It carries
  the same "guideline, not a dive computer" wording as the phone's no-fly
  page. A deadline is shown whether or not there is a surfacing to count an
  interval from: "Ready to dive" never hides a restriction.
- One large button: **Entered water**, or **Surfaced** while a dive is open.
  A dive opened on the phone counts: the screen shows it as in the water,
  so the button reads Surfaced. The watch has no entry of its own to close
  then, so the tap first takes the dive as the watch's: an entry at the
  phone's entry time, with no position, which the phone joins to its open
  dive (2b), followed by the Surfaced that closes it.
- Both timers tick on the watch from stored instants; the phone is not asked
  each second.
- **Honest about age.** The phone's values carry the time they were computed.
  When the watch's own mark is newer than the phone's data, the watch counts
  from its own mark. When the phone has not been heard from since before the
  last surfacing the watch knows of, the no-fly line is the watch's own
  estimate (below) and says "estimated".
- **No-fly without the phone** (my call). A dive marked on the watch is a
  draft, and the phone counts every draft as a decompression dive: 24 hours on
  the standard preset, 48 on strict. The watch applies that one rule itself
  from the preset the phone last sent, so the countdown starts at surfacing.
  The phone's value replaces it as soon as it arrives: as soon as the phone
  reports a surfacing at or after that dive's entry mark. The surfacing is
  not matched by the tap's own time, since a downloaded dive ends when the
  computer surfaced, which can be minutes before the tap.
- Nothing shown when there is no dive in the last 48 hours and none open:
  the screen offers the button and the compass.

#### 2b. Marks

- **Entered water** records the tap time and the watch's best GPS fix, starts
  the dive session (2e), and switches to the underwater screen.
- **Surfaced** writes and sends its mark at the tap, with no position. The
  session ends at that tap, so the app can be suspended a moment later (the
  wrist drops on a watch whose screen turns off), and a mark held back for
  GPS would not reach the phone until the app was next opened. The watch
  then waits up to 60 seconds for a fix taken after the tap (a receiver
  needs time after being underwater) and, if one comes, sends it as a second
  Surfaced mark for the same entry and the same moment. The phone closes the
  dive from the first and fills its empty exit position from the second, as
  it does for any Surfaced that arrives for a dive already closed.
- A file that is there and cannot be read is not an empty one. The system can
  start either app before its device is first unlocked after a restart, when
  its files are closed. The watch's queue and the phone's inbox then hold
  only what arrives, save nothing, and put what arrived after the stored
  marks once the file opens: an empty queue saved over the file would lose
  marks the other side already counts as delivered.
- Marks are sent to the phone in order and are never lost: they are queued on
  the watch until the phone confirms each one. Each mark has an id, so a mark
  delivered twice makes one draft.
- Watch marks become dives only when the phone app next runs, which can be
  hours or days after the dive, and after the computer was downloaded on
  another device. So a watch mark is placed by its own time, not by when it
  arrives, and it acts only on the bound diver's dives (my call). The time and
  position come from the watch, never from the arrival time or the phone's
  recorded track. A mark carries the watch's UTC offset at the tap
  (`utcOffsetS`), and the dive's clock time is read in that zone, not in the
  zone the phone is in when it applies the mark.
- **Entered water**, in this order:
  1. A logged dive of the bound diver (not a draft, not a plan) already
     covers the mark's time: from the tolerance the fill matcher uses
     (`fill_target_matcher.dart`) before the dive's start, to its end. A
     tap after a dive has ended is the next dive's, however short the
     surface interval. No draft is made. The mark's position
     fills that dive's entry position if it is empty. This follows #4370,
     where a Health workout merges into a dive already downloaded.
  2. The bound diver has a draft that was open at the mark's time (tapped on
     the phone as well): the mark joins it. The draft keeps its entry time
     and takes the watch's position if it has none.
  3. Otherwise it makes a draft, through the same path as the phone's
     buttons, so a planned dive within two hours becomes the draft.
- **Surfaced** names the Entered water mark it belongs to, and closes or
  fills only the dive that mark made or joined: the exit time and position
  for a draft still open, the exit position alone (if empty) for a logged
  dive. It never closes some other open dive. The position is taken only
  from a tap within the fill matcher's tolerance of that dive's end: one
  tapped long after is not where the diver came out.
- A mark is accepted however late it arrives. Four marks from two dives,
  delivered together, make two drafts, even if a newer dive is open on the
  phone by then.
- **The phone's own buttons are unchanged**: they act on the newest dive open
  on the device, whoever's it is (#4370). Two divers sharing one logbook, in
  the water together, one marked on the phone and one on the watch, can
  therefore leave two dives open at once, and a phone tap may close the
  other diver's. This is rare, loses nothing (both dives exist and both count
  for no-fly), and the existing six-hour question settles a dive left open.
  It is not solved further here (my call).
- The watch shows the bound diver's state only. A dive another diver has open
  on the phone does not put the watch "In the water". The state names its
  diver by id. When the link is switched off, or a state names another diver
  (the phone keeps only its latest state, so the "off" in between may never
  arrive), the watch forgets the marks the phone already has, as well as the
  site list: they were the last diver's, and the next diver is not shown
  that diver's surface interval. The entry of a dive still open is kept, and
  so is anything unsent. A mark made before a hand-over can reach the phone
  after it, so the same forgetting runs again each time a mark is confirmed,
  and until then another diver's surfacing is left out of the screen and
  another diver's entry out of the targets. A state about one diver says
  nothing about a dive another diver began: it does not close that dive on
  the watch, which stays open there to be closed with its own button.
- A mark is filed under the diver who made it, not under whoever the watch
  belongs to when it arrives. Each mark names the diver the watch belonged
  to when its dive began (a surfacing names its entry's), and the phone
  writes it to that diver's logbook only. A mark whose diver is no longer on
  the phone is dropped; one that names none goes to the bound diver. While
  the link is off, marks still wait.
- If the diver never taps Surfaced, the watch ends its session after six
  hours (2e) and the phone's existing six-hour question settles the exit time.
  The watch never invents an exit time. Once the phone's state shows that
  dive closed (no dive open there, and a surfacing after the watch's entry),
  the watch closes its own copy at the phone's time, so its button offers
  Entered water again. It does so on the watch alone, sending no mark, and
  only once the dive's entry has reached the phone: a surfacing the phone
  reports before then can be another dive's. A state the phone worked out
  before the watch's entry says nothing about that dive either, even when
  it names a later surfacing: a downloaded dive whose computer's clock runs
  ahead of the real time ends "after" a dive that began since.

#### 2c. Compass

- Shows the magnetic heading in large digits with the cardinal, and a ring.
- **Set bearing.** The diver sets a bearing to hold by turning the Digital
  Crown, by tapping "Use current heading", or by choosing a target (2d). With
  a bearing set the screen shows how many degrees left or right the diver is
  of it, and the **return heading** (the bearing plus 180°) is always
  visible, so nothing needs pressing underwater. A turn of the crown moves
  the bearing by its own size, one degree a click, from the bearing set or,
  with none, from the heading the diver points along now. Where the crown
  itself stands is never used, and the app never moves it: seen in the
  simulator, the crown reports fractions of a degree while it turns and a
  whole number at rest, and the system writes its own value over one the app
  sets during a turn. Its range is 0 through 360: a range that wraps joins
  its two ends (turning down from 0 gives 359.9), so one ending at 359 was a
  circle of 359 clicks, a degree short in every full turn.
- Headings and bearings are magnetic everywhere on the watch, so they match a
  console compass. A bearing worked out from GPS positions is true and is
  converted with the declination the watch reports for its position. While
  the watch does not know it (a watch with no compass, or before the first
  heading that carries a true one), a place is offered with its distance
  alone: a true bearing shown as magnetic would be off by the declination.
  The arrow that points at a target is drawn only from a heading the compass
  trusts. With no heading, or an unreliable one, the bearing's digits stay
  and the arrow gives way to the warning.
- When the compass reports low accuracy, or the magnetic field strength is
  far from the Earth's (a torch, a scooter motor, a dive computer on the same
  arm), the heading is shown as unreliable and not as a confident number.
- The compass works on the surface and underwater, with or without a dive
  open.

#### 2d. Targets (surface only)

GPS does not work underwater, so bearing and distance to a place are offered
only when the watch has a position.

- **Entry point**: where the watch's last Entered water mark was made. Named
  "Entry point", never "boat": a boat swings at anchor and a drift dive
  leaves it behind.
- **Sites and their map points.** The phone gives the watch the bound diver's
  sites that have a position (name, position, bearing to shore) and each
  site's map points (`site_features`: name, type, position). The watch lists
  the nearest first, using its own GPS, so the list is right wherever the
  diver has travelled without the phone knowing. Sending the whole set, not a
  nearby slice (my call), keeps this correct for a diver with thousands of
  sites: a few hundred kilobytes, refreshed only when sites change.
- Choosing a target shows its bearing and distance, updating as the diver
  moves, and "Hold this bearing" sets it on the compass. A site's bearing to
  shore is offered the same way: it has no distance, only a heading to set.
- Distances follow the diver's units: metres or feet up to a kilometre or
  mile, then kilometres or miles, as `UnitFormatter.formatGeoDistance` does.
  Clock times follow the diver's 12 or 24 hour setting.

#### 2e. Underwater

- **Underwater mode is a switch on the watch, labelled experimental and off
  in this release.** Whether a workout keeps the app alive below 6 m can only
  be learned on a real dive (see the in-water check), and this change is not
  held back for one. With the switch off, Entered water makes the mark and
  shows the compass, but starts no session, Water Lock or recording, and the
  watch sleeps as it usually does. The rest of 2e and all of 2f describe the
  switch turned on. A later change turns it on for everyone once the check
  passes.
- From Entered water until Surfaced the watch runs a dive session: an
  underwater-diving workout session, which keeps the app running, keeps the
  sensors delivering in the background and brings the app back on wrist
  raise. No restricted entitlement is involved.
- The underwater screen needs no touch: heading, degrees off the set bearing,
  the return heading and the time in the water, all at once. The watch turns
  on Water Lock at Entered water where the system allows; otherwise the diver
  turns it on as usual. To tap Surfaced the diver unlocks Water Lock.
- **The workout is not saved to Apple Health** (my call). The phone's
  automatic Health import (#4370) would take a saved diving workout with no
  depth for a dive and try to fill or merge the draft with it.
- The session ends on its own six hours after Entered water if Surfaced was
  never tapped, to save the battery; the dive stays open (2b).
- **Never fights another app.** The watch runs one workout at a time. If
  another app starts one (a dive computer app such as Oceanic+), this app's
  session ends: it closes the recording cleanly, marks it interrupted, keeps
  the open dive and its Surfaced button, and does not start a session again
  for that dive. It never restarts a session on its own.
- **No depth, decompression or gas on the watch.** The app is a navigation
  aid and says so on first launch, in the wording the no-fly page uses.
- **Watches not rated for diving** (my call). The surface features work on
  every watch the app installs on. Only Apple Watch Ultra models are rated
  for scuba; on any other watch, a one-time notice says that Apple rates this
  watch for shallow water only. It is shown at the first Entered water, or
  when underwater mode is turned on if that comes first: at Entered water
  Water Lock is then on and the notice would cover the dive's one screen.
  The mark and the
  session still work, since a snorkeller or a diver with the watch in a
  housing has a use for them.

#### 2f. Recording

- During the dive session the watch records its sensors to a file on the
  watch, for part 4. This part never reads the file back except to summarise
  it.
- What a recording must allow part 4 to work out for each second of the
  dive: the magnetic heading and its accuracy; whether the wrist was steady
  and level (so the heading can be trusted); how much the diver was moving;
  and kick rhythm. That needs attitude, user acceleration and the magnetic
  field at about ten samples a second, not just one heading a second. The
  exact fields and layout are the builder's.
- Each recording has a header: format version, start instant (true UTC) and
  the watch's UTC offset, watch model and system version, which wrist the
  watch is set to and the crown's side (the system knows both), the mark id
  of the Entered water it belongs to, and whether it ended normally, was
  interrupted, or hit the six-hour limit.
- Written so that a crash, a dead battery or an interruption loses at most the
  last few seconds.
- **Recordings stay on the watch in this part** (my call). No existing phone
  table can hold one honestly: nav tracks and profile samples would need
  invented positions or depths, and filling a draft deletes its profile data.
  The right home is a new synced table, and that belongs to part 4, with the
  code that reads it. An hour is about two megabytes (60 bytes, ten times a
  second); the watch keeps every
  recording until part 4 collects it and never deletes one on its own.
- After Surfaced the watch shows a short summary of the recording (length,
  longest gap, share of seconds with a trusted heading). This is also how the
  in-water check (below) is read.

### 3. The phone side

- **Settings.** A new "Apple Watch" section, on iOS only and only when a
  watch is paired: the switch that turns the link on, "For: <diver name>",
  whether the watch app is installed, and when the watch was last updated.
  Placed with the Apple Health settings. Gated by a new `DeviceCapabilities`
  field that is false on the web and off iOS.
- **What the phone sends**, whenever it changes (dives and their profiles,
  the open draft, the bound diver and that diver's settings, sites or site
  map points) and when the app opens. A burst of writes is gathered first,
  and requests made while a push is waiting its turn become that one push,
  since an import commits one site at a time and each push reads them all:
  - which diver it is about;
  - the last surfacing as a true instant, or the open dive's entry instant,
    both read as the no-fly time reads a dive's end: on the clock of the
    place the dive took place, not only the phone's own now;
  - the no-fly deadline and category, or none; the no-fly preset;
  - distance unit and time format (no depth is shown on the watch, so no
    depth unit is sent);
  - the time the values were computed;
  - the sites and map points of 2d, sent separately and only when they change.
    A list is counted as sent when it is queued, so one whose transfer then
    fails is marked as asked for and goes again with the next push, and the
    watch itself asks again when a list it was told of has not come after
    ten minutes. The watch keeps a list only when it is the one the state
    names by its hash: lists and states travel apart, so one that arrives
    late (the last diver's, after a hand-over) is dropped.
  Stored dive times are wall clock digits flagged UTC, not instants; they are
  converted with `fromWallClockUtc` before sending, and instants from the
  watch are converted back with `asWallClockUtc` on a local time. Conversion
  happens before any duration is added.
- **What the phone receives**: marks (2b). The native side keeps each
  received mark on disk until the Dart side has handled it, because the
  system can deliver to the app in the background before the Flutter engine
  exists.
- The phone's own Entered water and Surfaced buttons and lock screen actions
  are unchanged, and a dive opened on one device can be closed from the
  other.

### 4. Build, signing and tests

- The watch target lives in its own folder under `ios/`, named as the target,
  with an `Info.plist` naming the phone app as its companion; that is how
  Flutter's tooling detects a watch app and stops forcing the phone SDK on
  every target. It overrides the project's phone-only platform settings,
  takes its version and build number from Flutter's generated settings so
  they always match the phone's, and is embedded before the "Thin Binary"
  phase.
- The watch app uses no CocoaPods and no Flutter plugins.
- `.github/workflows/native-plugin-tests.yml` builds for the simulator
  without naming a device, which Flutter refuses once a watch app exists; it
  is changed here so the break does not surface on a later, unrelated change.
  `ios-runner-tests.yml` gains the watch folder in its path filters.
- **Watch logic is tested without a watch.** Bearing and distance, the return
  heading, degrees off, true to magnetic, the heading trust rule, the no-fly
  estimate, the mark queue and the recording file format are plain Swift with
  no system frameworks, built and tested test-first, and run in CI on macOS.
  The repo has two precedents for compiling and running Swift checks in CI
  without a simulator.
- The Dart side (the link service, the payload builder, mark handling, the
  site column) is tested as the rest of the app is, with the native channel
  faked.
- **Strings.** The watch app is localised into the app's twelve locales with
  a string catalog in the watch target, the first native localisation in the
  repo. It follows the watch's language. Arabic and Hebrew lay out right to
  left.
- **Order of work, to protect the iOS release:**
  1. An empty watch target that builds green in CI.
  2. One build-only run of the beta workflow from the branch
     (`beta.yml` with `skip-publish`), started or approved by the maintainer,
     to prove automatic signing can provision the new watch app id before
     anything depends on it. Only the first real upload after the merge
     proves App Store Connect accepts the watch bundle; that risk is
     accepted.
  3. Everything else.
- **No development build goes on the maintainer's own phone.** A build from
  this branch would migrate a real logbook to a schema version that is not on
  main. The watch app is first run on real hardware from the normal beta
  build, after the merge.

## What the in-water check must answer

Nothing at a desk can answer these. After the merge the maintainer turns on
underwater mode in the beta build, takes the watch on a dive deeper than 6 m
and reads the summary afterwards.

1. Does the recording run for the whole dive, below 6 m, with no gaps?
2. Does the app come back on wrist raise underwater, and does the display
   keep updating?
3. Can the app turn on Water Lock itself on an Ultra? Apple's page words the
   water-rating requirement in a way that may not cover it.
4. Does anything reach the app underwater (Action button, Digital Crown)? The
   underwater screen of this part is designed to need nothing. Part 3 is not:
   every one of its actions happens during the dive, so this answer decides
   how part 3 is operated at all. Note each input apart, with Water Lock on:
   turning the crown, pressing the crown, the Action button, the side button.
5. What happens when Apple's Depth app opens on submersion, and when a dive
   computer app is running: does this app's session survive, and does
   starting it disturb theirs?
6. Can a workout session start without asking for permission to write to
   Health, given that nothing is saved?
7. Can a haptic tap from the watch be felt through a wetsuit or drysuit cuff,
   and under a glove? Part 3's confirmations and optional reminders have no
   other way to reach a diver who is not looking at the wrist.
8. Is the screen readable at depth at a glance, in the size this part uses?
   Part 3 adds a second line of information to it.

If the check passes, a small follow-up change turns underwater mode on for
everyone. If 1 fails, the switch stays off and the fallback is designed as
its own change: Apple's shallow dive session (available to every developer,
6 m) for the compass and recording in shallow water, with an application for
the full entitlement. The recorder, the compass and the screens do not depend
on which kind of session keeps the app alive, so that part alone is at risk.

## Part 3: logging during the dive (#6244), planned

Issue #6244, opened by a contributor on 2026-12-28 after this change, asks
for the watch to be a logging companion during the dive. This section places
it in the program. It is not a design: each step below gets its own design
pass and its own issue, as every later part does.

**Decided by the maintainer on 2026-12-29:** all three of the issue's parts
are planned; they come next, ahead of path reconstruction; and they ship in
three steps, smallest first. #6244 stays open as the request the steps answer.

### The steps

**3a. Event markers.** One action on the watch stamps the moment: a sighting,
a failure, a change in conditions, a turn. A few shortcuts can be set up
beforehand, and a plain bookmark is given its category and words on the phone
after surfacing. Markers become the profile annotations the app already has
(#4109), so they are drawn, edited, synced and exported by what exists.
They travel as a new kind of mark, queued on the watch and confirmed by the
phone like Entered water and Surfaced, and they reach an unplanned dive by
the same matching on time. This step needs no dive chosen beforehand, which
is why it is first.

**3b. A prepared dive chosen at entry, and manual cylinder pressures.** The
phone keeps the watch supplied with the bound diver's prepared dives and the
cylinders set up on each, so the choice works with the phone out of reach.
Entered water then offers those dives, named by site and date, beside
"Unplanned dive". A chosen dive ties the whole session to that dive's id:
entry, surfacing, markers and readings go to it and to no other, and no
second draft is made. With nothing chosen, or nothing prepared, this
document's rules for an unplanned dive apply unchanged: placed by time, never
guessed. A pressure reading names a cylinder of the chosen dive and is set
with the Digital Crown in the diver's unit. It is stored at its own time and
marked as entered by hand, is never mixed into a transmitter's readings or
written over them, is drawn on the profile as points, and supports
consumption only across the stretches actually measured. Being asked for a
reading at the start, the end or on an interval is optional and can be
skipped.

**3c. Planned checklists, and plan against actual.** The checklist comes from
the plan attached to the chosen dive, with no separate step to send it: the
ordered milestones of an overhead route (#6159: segments, "T reached" rows,
"Back to" rows), or a reusable list of exercises for a training dive. The
watch takes a copy for the session, which the diver can reorder, add to and
cut short; the plan it came from is kept as it was, with its identity and
version, for the comparison afterwards. The next item is shown and is easy to
mark, with a start and an end for timed items. Items can be done out of
order, skipped, repeated or abandoned. On the phone, the dive shows what was
planned beside what happened, in time order, telling completed, skipped and
unfinished apart. This step waits for #6159 to merge.

### What holds whatever the designs decide

- **A logging aid, never guidance.** The checklist records what the diver
  did. It does not tell a cave diver where to go, and the wording and layout
  must not read as if it did.
- **Nothing is recorded that the diver did not mark.** A planned item is
  never marked as done by the watch, by the clock or by the phone.
- **A dive is never guessed and never doubled.** What was chosen at entry
  wins over matching by time. Nothing attaches to another dive silently.
- **What a transmitter measured stays as it is.** A reading entered by hand
  is always shown as one.
- **The dive comes first.** An entry that takes more than a glance and one or
  two actions does not belong underwater. Reminders are the diver's choice,
  and one can always be ignored without the watch insisting.
- **Not a dive computer, a pressure gauge or a compass to rely on.** The
  first-launch notice already says so, and this part must not weaken it.

### What part 2 already gives it

A queue of marks with ids that survives relaunches and is confirmed by the
phone; a watch bound to one diver; the phone's state kept current on the
watch; the dive session and its screen; the rule that a mark is placed by its
own time; and demo states for running every screen in the simulator.

### What it changes in this document

- **Messages.** The phone's state gains the prepared dives, their cylinders
  and, in 3c, their plans. Marks gain the id of the chosen dive, and there are
  new kinds: a marker, a pressure reading, a checklist item. The format's
  version exists for this (2b, 3).
- **Mark rules (2b).** A mark that names a chosen dive goes to that dive.
  The three rules for Entered water stay as the path for an unplanned dive.
- **The underwater screen (2e).** It was designed to need no input. Part 3
  needs input during the dive, so it depends on the in-water check's fourth
  answer, and on the seventh and eighth.
- **Non-goals.** Choosing a dive at entry and entering a pressure were ruled
  out of this part and are what part 3 adds; see the list below.

### Learned from running the watch app, for whoever designs part 3

- A page has about 160 points of usable height on the 49 mm watch and about
  125 on the 40 mm. A large number, one line under it and one button fill it.
  The concept screens in #6244 show three or four buttons or a list on one
  page; they are marked as illustrations by their author and will not fit as
  drawn.
- With Water Lock on, the touch screen does nothing. Unless the diver unlocks
  it, every action in part 3 has to work from the Digital Crown and the
  buttons, as far as the in-water check finds they reach the app.
- The system's standard button and its timer text both cost more room than
  they appear to; the app's own button style and clock are there to be used.

### Open questions for the design passes

- What "the plan attached to a dive" is in the data today: a planned dive, a
  planner plan, or the overhead plan of #6159, and what links it to a draft.
- Where a hand-entered pressure is stored so that it stays apart from a
  transmitter's series and still reaches the profile, consumption figures,
  sync, exports and consolidation.
- How a checklist template relates to the pre-dive checklist templates the
  app already has.
- Which prepared dives are sent to the watch: how many, and how far ahead.
- Whether a reminder is a haptic, a screen change, or both, and what is on by
  default.
- What each step means for the Wear OS app (part 5).

## Non-goals

- Reconstructing a path, storing recordings on the phone, or sending them to
  it (part 4).
- Wear OS and Health Connect (part 5).
- Complications, Smart Stack, tiles, Live Activities (part 6, #5255).
- Event markers, a dive chosen at entry, checklists, or cylinder pressures
  entered on the watch (part 3, #6244).
- Detecting the water or the surfacing automatically.
- Depth, temperature, decompression, gas or ascent rate on the watch. Part 3
  lets a diver write down a pressure read off a gauge; the watch still
  measures and works out nothing about gas.
- Saving anything to Apple Health from the watch.
- Notes, buddies, site choice or any dive editing on the watch. Part 3
  changes one of these: a prepared dive can be chosen at entry.
- Declination, or true bearings, on the phone.
- Navigating to typed coordinates, or a map on the watch.
- Named bearings per site beyond the one bearing to shore.

## Anti-goals (failure even if it works)

- The watch read as a dive computer, or the compass as a substitute for one
  the diver carries.
- Ending or disturbing another app's dive session.
- A mark lost, duplicated, or filed under the wrong diver.
- A surface interval or no-fly time shown as current when it is stale or
  estimated, without saying so.
- A heading shown as trustworthy when the compass says it is not.
- A recording lost to an interruption.
- An iOS release blocked or broken by the watch target.
- A bearing shown or stored without it being clear that it is magnetic.

## Constraints

- Everything shown, on the phone and the watch, follows the bound diver's
  units and time format.
- Schema: main is at v462 and open pull requests claim v463 to v469, so the
  site column takes v850 (renumbered from v470, v480, v760 and then v800 as main passed them); renumber again if main moves first. The column is
  nullable, so the compatibility floor does not move. The rung goes in
  `lib/core/database/migrations/ladder/rungs_v454_onward.dart` with a helper
  under `migrations/helpers/`, and nothing new goes in `database.dart`
  beyond the version.
- A new column on a synced table needs no serializer arm; the conflict
  catalogue, the site save census and the shared library field list are the
  guards that fail until it is registered.
- Native handler files in `ios/Runner` named `*Handler.swift` must be
  registered in the implicit-engine method
  (`test/platform/ios_scene_lifecycle_config_test.dart`), which runs again
  with a fresh engine when the scene reconnects. The watch session is one per
  process, so its owner is created once at launch, is not named `*Handler`,
  and the channel handler on top of it can be recreated.
- Only iOS. The macOS app gets nothing.
- Signing is automatic. The watch app is a new app id under the same team;
  it needs the HealthKit capability for the workout session.
- Apple's shallow dive capability (auto-launch on submersion, depth to 6 m)
  and the full entitlement (40 m, by application) are not used in this part.
- Usage strings for location, motion and Health on the watch say what this part
  does with each, in plain words.

## Approaches

Three ways were weighed on 2026-12-23.

1. **Apple Watch first, in stages** (chosen). Each stage is checked on
   hardware the maintainer owns and each review stays a manageable size. The
   watch stays alive underwater as a workout, which needs no approval from
   Apple. Wear OS users wait.
2. **Both watches in one change.** Twice the native code in one review, and
   the Wear OS half checked only in an emulator, which has no water and no
   real compass.
3. **Apply for Apple's dive entitlement first.** The proper dive session
   opens on submersion and measures depth to 40 m, which would also align the
   watch's clock with the dive. Nothing ships until Apple approves, approval
   can be refused, and it moves the app toward being a dive computer.

Within the chosen approach, three smaller choices:

- **When to merge: before or after the in-water check.** Holding the change
  until a dive confirms it keeps unverified code off main, but leaves a
  change with a native target and a schema version open for as long as that
  takes, while main moves under it. Splitting the underwater parts into a
  second change ships less and builds the watch app twice. Merging with
  underwater mode behind an experimental switch, off by default, was chosen:
  the surface features ship, the check runs on the normal beta build, and no
  development build touches a real logbook.
- **Bearing to shore: a site column or a site feature.** A feature reuses a
  table but makes a site-wide heading into a map point with a different
  meaning. The column costs more files and is what the issue asked for.
- **Recordings: on the watch, or in a new phone table now.** A table now
  would add the largest piece of sync work to a part that never reads it.
  Keeping recordings on the watch risks losing them if the watch app is
  removed before part 4, which was judged acceptable.

## Left to the builder

- Names of the target, folder, bundle id, channel, column, capability field,
  settings keys and providers.
- Watch screen layout, navigation between the screens, colours and type,
  within what each screen must show. The look is reviewed on the in-water
  build and in the pull request's screenshots.
- The recording's fields, sample rate and file layout, within 2f.
- How site data is packed and sent, and how changes are detected.
- The lowest watchOS version, at least the one that has the underwater-diving
  workout type.
- How the heading trust rule is tuned, within 2c.
- Whether the Swift checks run through `swiftc`, a package, or the watch
  simulator in CI.
- The wording of every string, within the product's voice.
