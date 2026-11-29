# Media overlay: every cylinder, and a smaller, tidier face

Issue: #5142. Size: a small change (short design).

## Intent

The dive computer face shown over photos and videos in the media viewer
(`PerdixFace`) shows one TANK pressure: the cylinder being breathed. Sidemount
divers, and anyone with transmitters on several cylinders, want every
cylinder's pressure at once, the way a Shearwater shows left and right in its
sidemount mode, or O2 and diluent in its CCR modes (request from the
Sidemount-Forum, linked on the issue).

While designing this, the maintainer asked for the whole face to be a little
smaller and for its spacing problems to be fixed, plus any polish that makes it
look nicer. Those are part of this change.

## What is wrong with the face today (measured)

Rendered from the real widget at its 300 px width (each cell about 91 px):

- The three cells in a row have no gap between them, so a full-width value
  runs into the next one: `18.4m` (88 px) touches the NDL `22`.
- Large values wrap onto a second line: `201.1ft` needs 123 px, `105:30` and
  `104.6m` 105 px. Deep dives, imperial units and dives past 100 minutes all
  hit this.
- The unit is drawn as large as the number, which spends most of that width.
- The face asks for `fontFamily: 'monospace'`, which Android resolves but Apple
  platforms do not reliably, so the face can render in a different font per
  platform.

## Goals

- On a dive where two or more cylinders have pressure data, the face shows
  every one of them, each with its own label, the breathed one marked.
- The face is about 17% smaller, and no value ever wraps or touches its
  neighbour, for any unit system, depth or dive length.
- The face looks the same on every platform.

## Non-goals

- No new setting. The cylinder display is automatic (decided).
- No change to which cylinder counts as breathed, to the gas cell, or to which
  data source supplies the pressures (the active source, as today).
- No change to the overlay's drag behaviour or saved position, or to anything
  outside the media overlay.

## Anti-goals

- A pressure that reads as belonging to the wrong gas. #4006 showed a lone,
  unlabelled TANK value next to GAS, which read as the breathed gas's
  pressure. Every pressure in the cylinder row carries its own label, so this
  cannot recur.
- A face whose cells jump around during a video, whether from transmitters
  dropping in and out or from digits of different widths.

## Approaches considered

1. **Cylinder row (picked).** TANK leaves the CNS / PPO2 row. A new row below
   it holds one cell per cylinder, three per row, wrapping to a further row
   for a fourth or later cylinder. Every pressure stays full size and
   labelled; the face grows by a row (two with four or more cylinders).
2. **Stacked in the TANK cell.** The face keeps three rows and the TANK cell
   lists each cylinder as a short line. Compact, but the numbers shrink and the
   cell grows tall with four cylinders. Not picked.
3. **Opt-in setting** (the issue's suggestion) keeping active-only as the
   default. Not picked: the #4006 problem was an unlabelled number, not too
   many numbers, and a setting is one most sidemount divers would have to find
   first.

## The design

### Cylinders

- **When the row appears:** when two or more cylinders in the pressure data
  for the drawn source have at least one reading anywhere in the dive.
  Otherwise the face keeps its single cell in the bottom row.
- **Single cylinder:** the cell's label changes from TANK to CYL. Behaviour is
  otherwise unchanged (the active-cylinder rule from #4006 still applies).
- **Heading:** the cylinder row sits under a CYLINDERS heading in the face's
  label style, with a hairline above it.
- **Which cells:** every cylinder with a reading anywhere in the dive, for the
  whole dive, in tank order. Readings are sampled as the profile readout
  samples them: a series' first reading is held back to the start of the dive
  and its last on to the end, so a stage whose transmitter first reports at
  30 min shows that pressure before then. A cell shows an empty value (`--`)
  only if its cylinder has no reading at all.
- **Cell labels:** Sidemount Left / Right roles read LEFT / RIGHT; CCR oxygen
  supply and diluent read O2 / DIL; any other cylinder reads its gas (as the
  GAS cell writes it, for example EAN50, Tx 18/45). Two cylinders that would
  share a label get a number after it (EAN50 1, EAN50 2), in tank order.
- **Breathed cylinder:** its label is drawn inverted (cyan background, black
  text), and its value stays full white. Other cylinders' values are dimmed.
  With no cylinder known to be breathed, nothing is marked and every value is
  full white.
- **Units:** pressures go through the active diver's pressure unit.

### Face size and spacing

- Width 248 px (was 300). Large values 22 (was 28), small values 13 (was 15),
  tighter panel padding and row gaps. The face's sizes stay named constants in
  its own file, as a device face's are off the app's type scale; padding and
  gaps use the `Spacing` scale.
- An 8 px gap between the three columns.
- No value wraps: a value too wide for its cell shrinks to fit (single line,
  scale down), which only the extreme cases need (a three-digit run time in
  imperial deco).

### Polish (picked by the maintainer)

- **Small units:** the number is drawn large and its unit beside it at about
  half the size (`201.1` with a small `ft`), as a real dive computer does. The
  unit text comes from the existing unit formatter, split from the number.
- **App font with fixed-width digits:** the face uses the app's own font with
  tabular figures instead of `'monospace'`, so it looks the same on every
  platform and digits do not shift sideways as they tick in a video.
- **Hairline border:** a faint border round the panel, and the hairline above
  CYLINDERS, so the face reads on bright, sunlit photos.

## Left to the builder

- Shape of the per-cylinder data on `PerdixFaceData` (the resolver produces
  role, gas label, duplicate number, pressure and active flag; the face turns
  them into localized text).
- How the number and unit are split (a formatter that returns both, or the
  existing formatting without the unit plus its unit symbol).
- New l10n keys for CYLINDERS, LEFT, RIGHT, O2, DIL, and the CYL value for the
  existing TANK label key.
- Checking that the draggable overlay still clamps correctly with the new
  size, and that the face fits a phone-width viewer with five cylinders.
