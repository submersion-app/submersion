# Divers in media, slice 3: divers marked on photos

Date: 2026-12-19. Part of issue #5887. Slice 3 of the programme in
[2026-12-18-divers-in-media-design.md](2026-12-18-divers-in-media-design.md).
Slice 1 (both engines run a diver detector) merged as PR #5889; slice 2
(the diver detector built and measured,
[2026-12-18-divers-in-media-pack-design.md](2026-12-18-divers-in-media-pack-design.md))
merged as species-pack PR #13 and app PR #5903.

## Why

A diver can tag themself or a buddy on a photo today, but every box is
placed by hand. The engines can now find the divers in a photo (slice 1),
and the pack's diver detector has measured numbers (slice 2): at its bar,
90.5% of marks are real divers and 85.3% of divers are found. This slice
puts those finds in front of the diver, so tagging a photo becomes saying
who each found diver is.

## Goals

- A photo the diver opens shows a mark on each diver the app found, as an
  unnamed fish shows a dot.
- Tapping a mark asks "Who is this?"; picking yourself or a buddy creates an
  ordinary people tag on that spot.
- A mark on someone the diver will never name can be dismissed once, and
  stays dismissed on every device.
- Photos already scanned for marine life are checked for divers without
  being scanned for animals again.
- An installed pack takes a same-version manifest that adds the diver
  model, downloading only that file (about 50 MB), when the diver asks for
  it.
- Diver finding is on by default in release builds on every platform,
  once memory has been measured with the extra model loaded.

## Non-goals

- Video. The video scan keeps dropping diver boxes until slice 4.
- Names in exported clips (slice 5).
- Suggesting a name ("Sam?"), or naming anything without the diver
  (programme spec, Non-goals).
- Syncing unnamed marks. They are derived data each device computes.
- Publishing the pack. That stays the maintainer's decision, taken when
  this slice ships.

## Anti-goals

- Fish results change, or a photo or library is scanned again for animals,
  because divers are now looked for.
- A name on a diver nobody named.
- A second copy of the models in memory on a phone near its limit.
- A dismissed stranger's mark coming back on another device.

## Decided by the maintainer

- **Publishing: the same pack version.** The 2026.11.20.0513 manifest is
  republished with the `peopleDetector` block and the two diver model files.
  This slice teaches the app to take that manifest in place.
- **An unnamed mark is a person dot.** It works like an unnamed fish's dot,
  with a person icon so the two cannot be confused. It stays quiet on a busy
  photo. A named diver keeps today's people tag look (white outline, name
  tab).
- **A dismissal syncs.** "Don't ask about this one" hides the mark on every
  device, through a new synced logbook table.
- **Built inside the existing identification service** (Approaches).
- **Every platform now.** Diver finding turns on for Core ML (iPhone, iPad,
  Mac) and ONNX (Android, Windows, Linux) in this slice, each measured
  first.
- **The diver model downloads when asked.** An installed pack offers it on
  the Marine life page, with its size and progress; nothing downloads on its
  own.

## Approaches

1. **Extend `MediaIdentificationService` (chosen).** The photo flow already
   decides whether the fish results are current. It gains a second,
   independent decision: has this photo been checked for divers with the
   installed pack's diver model? When the fish run is redone anyway, the
   divers come from the same engine pass. When only the diver check is
   missing, a new diver-only engine call runs the diver model alone (about
   17 ms a photo). One queue, one model load, and the viewer trigger and
   "Find species" already route through it.
2. **A separate diver service with its own queue.** Would load the models a
   second time. The iPhone measured 944 MiB free at the photo stage's peak.
   Rejected.
3. **Catch up by re-running the whole fish analysis.** No engine change, but
   a new fish run can change fish results and reset decisions: the
   programme's first anti-goal. Rejected.

## The design

### 1. The diver check of a photo

A photo's diver check is its own record, apart from the fish run, in the
device cache database (`LocalCacheDatabase`, version 29):

- **One check per photo:** the media id, the diver model's id (the
  `peopleDetector` block's `id`) and when it ran.
- **The marks it found:** a normalised box (0 to 1 against the full image,
  as people tags and fish boxes are) and the detector score, best first.

A check is stored only when the engine looked: a photo whose diver model
failed (`peopleFailure`) or did not run (`people` null) gets no check, so it
is tried again; a photo with nobody in it gets a check with no marks.

A photo needs a diver check when the pack has a diver detector this device
can run, diver finding is on, and the photo has no check made with the
installed diver model's id. A new diver model id (a measured number
changed) means checking again; the fish run is not touched either way.

Every device makes its own checks. A photo whose fish run came from another
device is still checked here; only its fish results are left alone, as
today.

The marks and checks are removed with the photo, next to
`IdentificationCleanup`'s removal of embeddings.

### 2. When a photo is checked

Marks are only seen on an open photo, so a photo is checked for divers when
it is opened, or whenever its fish run is made:

- **Opening a photo** (`IdentificationTrigger`, the dwell and the "identify
  on open" setting). Today it asks for fish; the service now works out both
  decisions. If the fish run is current and only the diver check is missing,
  it runs the diver-only call. If the fish run is redone, the diver boxes
  from that same pass are stored as the check, with no second call.
- **"Analyse again"** redoes both.
- **"Find species"** stores the diver boxes of every photo it analyses for
  fish. It does not count or visit a photo that needs only a diver check.

What counts a photo as checked (`upToDate`, a dive's "all checked", the
batch planner, Home's new-media hint) is unchanged. Otherwise every scanned
photo in every logbook would read as unchecked the day diver finding turns
on, and a batch run would offer the whole library as a species scan
(builder's call, made in review).

Video items are left out of every diver decision in this slice.

### 3. The diver-only engine call

`VisionEngine` gains a call that runs only the people detector on one photo
and returns its boxes (or the failure), with the same reading as the full
analysis: threshold, suppression best first, the pack's cap. Both engines
implement it:

- **Core ML (Swift):** `VisionPipeline` runs the loaded people model on the
  decoded photo, skipping the animal detectors, classifier and crops.
- **ONNX (Dart):** the pipeline's existing `_detectPeople` on the photo.

It needs the same loaded models as the full analysis (the people model is
part of `VisionModels`), so no second load. Calling it with no people
detector loaded is an error the service never makes.

### 4. Marks on the photo

A new layer beside `PhotoIdentificationLayer` in the media viewer, shown
under the same conditions (labels shown, the photo current, tag mode off),
draws a person dot at each mark that is:

- from the current check,
- not covered by a people tag on the photo (a tag whose box overlaps the
  mark by most of the smaller box; a tag covers only the one mark it
  overlaps most, so naming a near diver leaves a far diver inside their
  box to be asked about), and
- not dismissed (section 5).

The dot follows the fish dot's geometry, size and zoom behaviour
(`TrackLabelGeometry`, `TrackDot`), with a person icon. It is hidden when
labels are hidden. Its semantics label reads as an unnamed diver to tap.

A person dot hides an unnamed fish dot whose box overlaps the mark at an
IoU of 0.5 or more: the animal detectors sometimes box a diver, and two dots
on one diver would fight for the tap. This is display only; the fish rows
stay as they are. A named fish's pill is never hidden. Person dots are the
same in every label mode (builder's call, made in review).

Tapping a dot works as tapping a fish dot does (`LabelTap` through the
viewer's tap layer) and opens the people picker (`showPersonPickerSheet`,
titled "Who is this?") with one extra action, "Don't ask about this one".

- **Picking a person** holds a people tag on the mark's box in the photo's
  sitting, through the same `PersonTagEdits.add` path hand-tagging uses,
  followed by the same "add this buddy to the dive" offer. It is written on
  Save, as hand-placed tags are. Once saved, the tag hides the mark.
- **"Don't ask about this one"** holds a dismissal in the same sitting,
  written on Save. Cancel undoes either.

Picking a person already tagged on the photo moves that tag to the mark's
box, as `addTag` does today.

### 5. Dismissals

A new synced logbook table records "do not ask about this diver": the
media id (deleted with the media), the dismissed mark's normalised box,
and the usual sync columns (`hlc`, created and updated times). It is
written only by "Don't ask about this one" and never edited.

On any device, a mark is dismissed when a dismissal on its photo overlaps it
at an IoU of 0.5 or more. Marks are computed per device and the two
engines' boxes for the same diver differ slightly (slice 2 measured 0.95 or
more), so a dismissal is matched by overlap, never by a mark's id.

A dismissal is a logbook record like a people tag: it goes through the
serializer, the change log policy, backups and anything else that lists
every synced table. There is no list of dismissals to manage in this
slice; a dismissed diver can still be tagged by hand with "Tag people".

Unlike a fish rejection, a dismissal is not brought back by "Analyse again"
or "Check again". A fresh fish run reopens rejections because a new model
may name the fish differently; the same diver model finds the same
stranger again, so the answer still stands. The table has no deletes beyond
its photo's (builder's call, made in review).

### 6. Taking the diver model into an installed pack

Today a same-version manifest is taken in place only when nothing but the
naming levels, credits, names file or other engines' files changed
(`adoptableFrom`). It now also allows a `peopleDetector` block that was
added or changed, with this engine's diver model file:

- **The rule** (`species_pack_manifest_adoption.dart`): the comparison
  leaves out the people block and this engine's people model file.
- **The offer** (`SpeciesPackController`): when the published manifest is
  the installed version plus a diver detector for this engine, and diver
  finding is on, the installed pack state carries the offer and its size.
  The background check never downloads it. Until the diver accepts, the
  installed manifest stays as it is, so nothing looks for divers.
- **The Marine life page** shows the offer with the pack: "Find divers in
  photos", the size (about 50 MB) and a download action. While it
  downloads it shows progress and can be cancelled; a failure says so and
  offers it again. Wording and layout are the builder's, from the page's
  existing pack rows.
- **The download:** the controller downloads that one zip, checks its size
  and SHA-256, unpacks it beside the other models and then writes the
  adopted manifest, as the names file is handled. A partial download never
  counts as the pack. Other same-version changes (naming levels, names)
  are still taken on their own, as today, without the diver model.
- **A new install** of the pack downloads the diver model with the rest of
  its engine's files, as listed; no separate offer.
- **The engine** reloads with the diver model at the next photo (the
  service's pack changes), and a Core ML model is compiled once, as an
  install does.

A failed or cancelled download leaves the old manifest in place and the
offer standing.

### 7. Turning it on

`diverDetectionEnabled` (`lib/core/constants/feature_flags.dart`) defaults
to on, on every platform, once memory has been measured with the diver
model loaded, with the app's memory readout (developer guide, "Memory") in
a profile or release build:

- **Mac:** the harness measurement from November, repeated with the people
  model in `VisionModels`.
- **iPhone:** a Memtest build (own bundle id, stripped entitlements, never
  replacing the installed app) on the maintainer's iPhone, reading the
  photo stage's footprint and what is left at its peak. The photo stage
  measured 2,388 MiB of 3,376 with 944 MiB left at its peak. The diver model
  is the fish detector's size, and the fish detector alone took about
  131 MiB of Neural Engine memory (November's figures), so about that much
  more is expected.

- **Android:** a phone at the app's floor, the photo stage and a
  "Find species" run over a dive of 20 or more photos, with and without the
  diver model. The diver model should add about its own size to the
  footprint (it is widened to 32-bit, so about 100 MB), and the app must not
  be stopped by the system during the run.
- **Windows:** the same on a PC; it stands for Linux, which runs the same
  ONNX engine, unless a Linux machine is at hand.

If one engine's platforms fail their bar, the flag can turn on for the
other engine only, and the numbers go to the maintainer.

The measurement is a step before the pull request opens. If what is left
at the peak falls below 512 MiB (the builder's call, made
here: about half of today's margin), the flag stays off and the numbers go
to the maintainer before anything else; the slice can still merge with the
flag off.

The `--dart-define=DIVER_DETECTION=false` switch stays, to turn it off for
a build.

## Range of divers

- **A photo with many divers:** at most 12 marks (the pack's `maxBoxes`);
  slice 2 found at most 10 real divers in one image.
- **A library of thousands of photos:** checks happen only as photos open or
  as "Find species" runs; nothing sweeps the whole library.
- **A photo with nobody:** a check with no marks, never asked again.
- **A diver with marine life identification off, or no pack:** nothing
  changes.
- **Phone and desktop widths:** the dot scales with the photo's zoom as the
  fish dot does; the picker is the existing sheet.

## Testing

TDD, as the app tests today; only the changed test files run locally.

- The diver decision: needs a check with no check, with another model's id,
  with diver finding off, with no diver detector; a failed or missing
  people result stores no check; an empty one stores a check with no marks.
- The service: a current fish run plus a missing check runs only the
  diver-only call and leaves the fish run and its rows untouched; a fish
  re-analysis stores its diver boxes as the check; "Find species" counts a
  photo needing only a diver check.
- Both engines' diver-only call returns what the full analysis's `people`
  returns on the same photo (the ONNX side in a Dart test; the Swift side
  through the vision tool, as slice 2 measured).
- Marks shown: a mark covered by a tag is hidden; a dismissed mark is hidden
  by overlap (0.5 shown on one side, 0.49 not hidden); hidden with labels
  hidden.
- Naming: picking a person holds a tag on the mark's box, written on Save;
  Cancel leaves nothing; "Don't ask about this one" holds a dismissal.
- Dismissals sync: the serializer round trip, the change log, a backup.
- Adoption: a same-version manifest that adds the people block is offered;
  one that also changes a fish model is not; the background check never
  downloads it; accepting downloads, checks and unpacks the zip and writes
  the manifest after; a failed or cancelled download keeps the old manifest
  and the offer; no offer with diver finding off.
- Widget screenshots for the pull request: a photo with person dots beside a
  fish dot, the picker with "Don't ask about this one", a named diver, and
  the Marine life page's diver model offer and its progress, in light and
  dark, phone and desktop widths.

## Left to the builder

- Names of the tables, columns, types, providers and the engine call.
- How the check and the fish run share one pass in the service's code.
- The person icon (from the app's icon set) and the dot's colour, from the
  theme.
- Where the dismissal action sits in the picker sheet.
- The exact log lines.

## Open for the maintainer

- The Memtest build on the iPhone (section 7) needs the maintainer's phone
  and his hands to install it.
- Which Android phone and Windows PC the measurements run on (section 7).
