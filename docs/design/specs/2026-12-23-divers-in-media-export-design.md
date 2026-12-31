# Divers in media, slice 5: diver names in exports

Slice 5, the last, of issue #5887. Release v1.8.9. Programme spec:
[2026-12-18-divers-in-media-design.md](2026-12-18-divers-in-media-design.md).
Slice 3 (photos):
[2026-12-19-divers-in-media-photos-design.md](2026-12-19-divers-in-media-photos-design.md).
Slice 4 (video):
[2026-12-21-divers-in-media-video-design.md](2026-12-21-divers-in-media-video-design.md).

## Intent

The programme's goal: "a named diver's name follows them while it plays and
can be included in an exported clip". Slice 4 made the name follow the diver
in the player. The Export with overlays sheet (issue #5143) already burns
species names that follow animals into a clip or a photo, but it draws no
people at all, not even a hand-placed people tag. This slice lets a diver
include the names of the divers they named, drawn as the player draws them.

A shared clip can travel anywhere, so a buddy's name goes into one only when
the diver chooses it.

## Goals

- The export sheet has its own "Diver names" switch, apart from species
  names.
- With it on, every diver named in the player is named in the export: a
  person marker on the diver, a thin line, and the name in a pill above
  (below, with no room above), following the diver through a clip exactly as
  the player shows it.
- The same switch covers photos: a photo's named divers get the same marker
  and pill.
- The sheet's preview shows the names where the export will draw them.

## Non-goals

- Unnamed divers. A person dot never leaves the app (programme decision).
- People tags that name no detected diver: a hand-drawn box on a photo that
  covers no diver mark, a video tag that names no track (a frozen moment), a
  face box inside a diver. They have no diver to follow, and the player draws
  them as boxes, not as named divers.
- Keeping pills apart when they would overlap. Two pills can touch in the
  player today, two fish or a fish and a diver; the export matches the player
  (decided).
- A person icon or any other new marking inside the pill (decided: match the
  player).
- A fade in and out. Fish names fade (issue #5375); the player's diver layer
  does not, so the export's diver names do not either (decided: match the
  player).

## Anti-goals

- A name on someone the diver did not name. The export takes the player's
  naming rules as they are (`tagsNamingTracks`, `nameAt`, `diverPillTags`):
  it never names a track or mark the player would leave unnamed.
- A buddy's name burned into an export the diver did not choose to name
  people in. The switch starts off.
- Species names change in any way because divers are exported.

## Decided with the maintainer

1. **A separate switch**, "Diver names", under the species switch. Not folded
   into species names.
2. **Off the first time, then remembered** on the device, as the other
   switches are.
3. **Photos too**, under the same switch.
4. **Match the player** where a diver's pill and an animal's pill are close:
   the person marker and the joining line tell them apart, and nothing moves
   pills apart.

## Approaches considered

1. **Diver names as their own layer beside species names (chosen).**
   `OverlaySources` carries the item's named divers. A new runs function
   keys them on the same 100 ms beat and the same geometry the player uses,
   and the timeline builder draws a person marker, a line and a pill for each.
   Costs a second runs function beside the species one.
2. **Named divers disguised as accepted species tracks**, so the species runs
   take them unchanged. Less code, but the marker would be a plain dot, names
   would pass through the species-name map, and the species switch would
   govern them, against decision 1. Rejected.
3. **The player's diver layer rendered per frame.** The export draws each
   sprite once and moves it by keyframes; a per-frame render is far too slow
   for a long clip. Rejected.

## The design

### 1. The choice

`OverlayExportChoices` gains `divers`, default false, stored under a new
preference key beside `overlay_export_species`. It is part of equality and
`copyWith`. The sheet's effective choices turn it off for an export when no
selected item has a named diver, as the other layers are.

### 2. What an item can draw

`readOverlaySources` reads the item's named divers under the conditions the
viewer draws them, which differ by kind today:

- **Both:** marine life labels are shown and diver detection is enabled
  (`marineLifeLabelsShown`, `diverDetectionEnabled`).
- **A video** also needs a diver model in the installed pack
  (`peopleDetectorPath` non-null), as `videoDiversShown` does.
- **A photo** does not: the photo viewer draws named divers from stored marks
  whatever pack is installed (`namedDiverMarksShown`), so the export does
  too (builder's call: match the viewer, never leave out a name it shows).

The viewer's label mode is not a condition: the species export already reads
as playing whatever the label mode is, and diver names follow it (builder's
call). Otherwise an item has no named divers.

It reads providers once, as it reads species, never by watching:

- **Saved tags only.** The tags are the item's saved people chips
  (`mediaPeopleChipsProvider`), not an open sitting's held ones, as species
  tags are read.
- **A video:** its tracks (`videoDiverTracksProvider`), and the tags naming
  each track (`tagsNamingTracks`). Only tracks some tag names are kept. A
  dismissal never matters here: a named track shows despite one, and an
  unnamed track is never drawn.
- **A photo:** its diver marks (`diverMarksProvider`) and the tag naming each
  (`diverPillTags`, over the chips with a box), as `namedDiverMarksShown`
  pairs them.
- **The name** is resolved when read: the localized "Me" for the diver's own
  tag (`media_people_me`), else the chip's buddy name, as the player shows
  it. A tag whose name is empty is left out (builder's call: a pill with no
  text names nobody).

`OverlaySources` gains:

- `divers`: for a video, each named track's path with its naming tags and
  their names; for a photo, each named mark's box with its name. The exact
  shape is the builder's; it must be sendable to an isolate (no widgets, no
  `ref`).
- `diverReason`: why diver names cannot be drawn, or null. A new
  `LayerUnavailable.noNamedDivers` covers every case (no diver found, none
  named, diver finding off): the diver does not need to know which. A failed
  read leaves the item with no named divers, logged, as a species read does.

### 3. Where a name is, over time

**A video.** A new function, beside `speciesLabelRuns`, steps the clip every
100 ms. At each step, for each named track:

- the box is `smoothedPathBoxAt(track.path, ms)`, as the player's diver
  labels use; none means the diver is out of view at that step;
- the name is the tag nearest in time (`nameAt`), as the player shows it;
- the marker and the pill's centre come from `TrackLabelGeometry.of` on the
  box laid out on the output frame at the layout's scale, as the species
  keys do (`_keyAt`).

A run continues while the diver stays in view, the pill stays on the same
side, and the name stays the same. A step out of view, a pill changing sides,
or a change of name (two tags on one track) closes the run and starts
another. Runs are drawn in full from first to last key, with no fade. The
work runs off the UI isolate for a clip, as the species runs do.

A shared helper gives the keys at one moment, for the preview, as
`labelKeysAt` does for species.

**A photo.** One key per named mark at its box, as `photoLabelRuns` does.

### 4. Drawing

In `buildOverlayTimeline`, with `choices.divers` on and named divers present,
each run draws:

- the line, the same `TrackLine` sprite the species use;
- the marker, `TrackDot(icon: Icons.person)`, with room for its shadow, at
  the marker's place;
- the pill, `TrackPill(name: name, kind: TrackLabelKind.accepted)`, kept
  inside the frame as species pills are (`_keptInside`).

These are the pieces `namedDiverLabelParts` lays out in the player. Each
picture is drawn once and reused, as species sprites are. Diver names are
drawn after species names and before the profile and the face, so they sit
above animals' names and under the dive layers (builder's call). Progress
counts diver runs with the rest.

### 5. The sheet

- **The switch:** "Diver names", shown wherever the species switch shows
  (`marineLifeLabelsShown`) and diver detection is enabled. Off and disabled
  with the reason under it when no selected item has a named diver ("No
  divers named"), as the other layers are; that includes a selection of
  videos with no diver model installed (builder's call: the sheet does not
  read the pack, and the reason is true).
- **Its subtitle**, when available, counts the named divers across the
  selection, so a diver who named people sees the switch is for them: "1
  named diver" or "2 named divers" (a plural ARB message). A diver named in
  two items counts in each (builder's call: a count of named tracks and
  marks, not of people).
- **The preview** draws the previewed item's diver names at the scrubbed
  moment, with the same pieces and the same positions as the export, when
  the switch is on.

New strings go through the ARB files with translations, as every sheet
string does.

### 6. What does not change

- Species names, their runs, fades, sprites and reasons.
- The player, the photo viewer, naming, dismissals, and every stored row.
- What counts as analysed or checked.

## Range of divers

- **No named divers anywhere in the selection:** the switch is off and
  disabled with its reason; the export draws no people.
- **A crowded frame:** at most the people detector's `maxBoxes` per video
  frame, and 12 marks per photo (`maxDiverMarks`); pills may overlap as in
  the player.
- **A one-hour clip:** 36,000 steps of 100 ms over a handful of named
  tracks, off the UI isolate; sprites are one per distinct name and fade
  level, so a long clip adds a few images, not thousands.
- **A short clip, a photo:** one run or one key per diver.
- **Two tags on one track:** the name changes at the midpoint between their
  moments, as the player's does, starting a new run.
- **Diver finding off (the build flag):** no switch, no names.
- **No pack or no diver model:** videos carry no names and the switch shows
  its reason; photos keep the names the viewer shows.
- **Phone and desktop widths:** the sheet adds one row; the preview scales
  with its frame as species labels do.

## Testing

TDD; only the changed test files run locally.

- Choices: `divers` defaults off, round-trips through `copyWith` and
  equality, and is stored and read under its key.
- Sources: a video with a track a saved tag names gives one named diver with
  the resolved name ("Me" and a buddy); an unnamed track, a dismissed unnamed
  track and a held (unsaved) tag give none; diver finding off gives none
  and the reason, and so does a video with no diver model; a photo with a
  mark a tag covers gives one with or without a diver model, a tag covering
  no mark gives none.
- Runs: keys follow the smoothed path at 100 ms; a step out of view, a pill
  changing sides and a change of name each start a run; no fade (the run's
  ends are its keys'); a photo gives one key per named mark.
- Timeline: with `divers` on, a run's line, person marker and pill are
  placed; with it off, nothing; species placements are identical with and
  without divers.
- Sheet: the switch shows off by default, counts named divers in its
  subtitle, is disabled with its reason when none, and the effective choices
  turn it off then; the preview draws a diver's pill with the switch on and
  none with it off.

## Left to the builder

- The names and shapes of the new types and functions, and where the diver
  runs live (a file of their own beside `species_label_runs.dart`).
- Whether the species and diver key geometry share a private helper.
- The exact strings, within the decisions above.
