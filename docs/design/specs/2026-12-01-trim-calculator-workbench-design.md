# Trim Calculator: the workbench (design)

Issue #5249 and a new redesign issue (to be opened), on the branch of PR
#5250. Follows `2026-11-29-trim-calculator-two-starts-design.md`, which
this replaces where they differ; the section "What changes from the
two-starts design" lists each difference.

## Why

Eric's review of the calculator as shipped in v1.8.x (2026-11-30):

- The page's width is capped, and should not be.
- The From behind picture is unusable and its labels are a wall of text.
- The weights have plus and minus buttons and cannot be typed, and the
  section is called "Your lead".
- In the rig section, fields that hold two or three characters run the
  full width of the page.
- "The whole thing is a complete mess from a usability standpoint. Make it
  intuitive and beautiful."

What the code does today, which explains each:

- `TrimStartScroll` centres one scrolling column no wider than
  `kTrimCalculatorMaxContentWidth` (1200). The cards stack: rig, lead,
  diver, verdict, gear. The verdict and "What would level you" come after
  every input, usually below the fold.
- `TrimFigure` draws in a fixed viewport sized for every pose and is capped
  at `maxFigureHeight` 260, so the diver is small in a wide, mostly empty
  card. The artwork's dark gear sits on a dark card in dark mode.
- `TrimBehindView` is held to 220 to 340 logical pixels beside the side
  view and labels every piece on a spot that has sides, whatever it
  weighs. On Eric's rig six of ten labels were 0.0 lbs items (a cutter, a
  torch, two computers, a spool, a reel) that cannot roll a diver.
- `TrimLeadCard` shows a weight as text between two `IconButton`s.
- `RigComposer` (shared with the Weight Calculator) lays body weight,
  height and body fat out as full-width `NumberField`s, and
  `PlanRigProfileSliders` adds two full-width sliders.

## Goals

- A diver opens the page to **work the rig** (Eric's choice over "get the
  answer first"): a large diver they can drag weights on, with what they
  carry beside it and the verdict always in sight.
- Change a number and watch the diver react without scrolling.
- Use the window's whole width.
- A rear view big enough to read and drag on, that names only what can
  roll the diver.
- Every weight is a field that can be typed in.
- Controls sized for what they hold.
- Fixes can be applied with one tap.

## Non-goals

- Changing the trim model, the fixes it suggests, or the diver artwork.
- Saving anything to a dive, a plan or the equipment. The one existing
  save, the rig editor's "save to profile" for body measurements, stays as
  it is.
- Changing the dive page's Weights and buoyancy card.
- Changing the Weight Calculator beyond the shared rig fields' sizes.
- Moving gear or cylinders to other spots (as decided on 2026-11-29).

## Anti-goals

- A page that looks changed but still needs scrolling between an input and
  its effect on a desktop.
- Labels for things that weigh nothing.
- A control a diver has to discover by accident (tap-to-cycle).
- A fix whose Apply leaves the diver somewhere other than the "Then" line
  promised.

## Constraints

- Colours, type, spacing and radii come from
  `docs/developer/ui-conventions.md`; no literals. A colour the scheme has
  no role for goes in a `ThemeExtension` registered on every preset.
- Units follow the active diver's settings everywhere (kg or lbs, m or ft,
  cm or ft and in).
- Both ends of the range: a rig with no weights and one with twelve; three
  gear items and thirty; a single cylinder, doubles and sidemount; phone
  and desktop width; text at 1x and 2x; left-to-right and right-to-left.
- Twelve locales: every new string is added to every `.arb` file, and
  strings no longer used are deleted.
- Files stay small (800 lines at most, 200 to 400 typical); TDD; the
  repo's architecture tests pass.

## Approaches considered

For the page's shape (mockups shown to Eric, 2026-12-01):

1. **Diver with a side panel (chosen by Eric).** The stage stays in view
   while the panel scrolls on its own.
2. Two big views on top, one table underneath. Biggest diver, but editing a
   long rig scrolls away from it.
3. The diver is the whole page, click a piece to edit it. Cleanest, but the
   numbers are a click away and entering a rig is slow.

For left and right balance:

1. **A real rear view beside the side view (chosen by Eric).** Pitch and
   roll in sight together.
2. One stage with a Side | Behind switch. Largest rear view, one at a time.
3. No rear drawing, a left tray and a right tray. Simplest, no picture of
   the lean.

For building it:

1. **Rebuild the shell, keep the engine (chosen; Eric said proceed).** The
   trim maths, `TrimTryoutController`, the artwork, both geometries and the
   drag recognisers stay. The page layout, the rows, the rear labels'
   filter, the rig block's layout and Apply are new.
2. The same in three PRs. The page would look half-finished between them.
3. A new page beside the old one. Doubles the code for a tool days old.

Delivery: **folded into PR #5250 (chosen by Eric)** rather than a separate
PR stacked on it.

## The page

**It opens as its own full-window page (chosen by Eric)**, as the Dive
Planner does (`PlanningToolPresentation.pushedPage`), with a back button
to Planning, and no longer in the Planning detail pane. Beside the 440
wide Planning list a 13 or 14 inch laptop leaves a pane of only about 800
to 870, too narrow for the stage and panel. Full window, a 1440 wide
laptop gives about 1250 to 1360. The dive page's Check trim link
(`?dive=<id>`) opens the same page on From a dive, as today. The page's
embedded form (`embedded`, `PlanningToolPane`) goes if nothing else uses
it.

Wide layout, from 1100 logical pixels of content width:

```text
+--------------------------------------------------------------------------+
| [From your gear | From a dive]  #412 Blue Heron Bridge [Change dive]     |
|            Slightly feet-heavy, no roll   [Level me: 2 fixes]   [Reset]  |
+---------------------------------------------+----------------------------+
| From the side              | From behind    | Rig        (From your gear)|
|                            |                |  Equipment [Use set][+ gear]|
|   [Trim Weights 4.0 lbs]   |   2.0 Trim  o  |  Cylinders [AL80 v] [+]    |
|        ___====___  /       |  o  Weights    |  Water [Salt|Fresh|Brackish]|
|   O===|________|==/        |   3.0 Integr.  |  Body [176]lbs [5]ft[10]in |
|    \   [Integrated 6.0]    |                |       [18]%                |
|                            |                |  Dive [60]ft for [45]min   |
|  Slightly feet-heavy [--=] |  No roll [-|-] | Weights            10.0 lbs|
+----------------------------+----------------+  Trim Weights  [4.0]lbs  x |
| Arms --o--   Knees ----o   | Cylinder -o-   |   [Trim pockets v] [L|S|R] |
| Time in the dive ---------------------o--   |  Integrated..  [6.0]lbs  x |
| Try-out: nothing is saved to the dive.      |   [Hip pockets v]  [L|S|R] |
|                                             |  [+ Add weight]            |
|                                             | Gear                       |
|                                             |  XDEEP Zen     sinks 0.8   |
|                                             |  al80         floats 1.9   |
|                                             |  > 6 more light items      |
|                                             |  [+ Try an item]           |
+---------------------------------------------+----------------------------+
```

### The bar (pinned)

Outside every scroll view, under the page's app bar.

- The start switch, as today.
- From a dive: the dive's number and site, with the place, date and entry
  time on a second, muted line when there is room, and Change dive.
- The verdict in words (`trimVerdictLine`), such as "Slightly feet-heavy,
  rolls slightly left".
- **Level me**, with the number of fixes. With no fix and a level diver it
  reads as level (not a button). With no fix and a diver that is not level
  it says nothing helps (the existing empty case).
- **Reset**, enabled once anything in the try-out differs from where it
  started, with a short "Changed" marker beside it. From your gear it
  resets the trim edits only, never the shared rig, as today.
- On a narrow width the bar wraps to two rows: the switch and dive, then
  the verdict and actions.

### The stage

Two tiles side by side, the side view three parts wide to the rear view's
two; under them one strip of sliders and the try-out line.

- Each tile has a caption ("From the side", "From behind"), its diver, and
  **its own gauge under the diver** (pitch under the side view, roll under
  the rear view), as decided on 2026-11-29.
- **Contrast follows the gear figure's rule**, not a special backdrop. A
  tile's fill is one of the surfaces `figurePaletteFor` already
  guarantees (`surface`, `surfaceContainerLow`, `surfaceContainer`). The
  body tone comes from that palette (1.6:1 off those surfaces), and the
  trim painter edges any painted piece that blends into the tile with the
  palette's rim (3:1), as the gear figure does (issue #3181). The artwork's
  fills and paths do not change; the rim is drawn by the painter. No single
  backdrop can give 3:1 to both the fixed dark and light gear fills, which
  is why the rim, not the backdrop, carries it.
- The side diver fills its tile's width: `TrimFigure`'s height cap is
  raised to what the tile allows. The viewport stays fixed, so the diver
  holds its size and place while posed, but it may be tightened to the
  measured reach of every pose at full tilt plus the room chips need,
  where the present 550 by 280 leaves dead margin.
- The rear diver fills its tile. Its width is no longer clamped to 220 to
  340.
- A tile is as tall as its diver needs at the tile's width, within a
  minimum (about 240) and a maximum (about 520); it is not stretched to
  the window's height, so no tile is mostly empty. The left column scrolls
  on its own when the window is shorter than its content.
- Sizes to hold, with the viewport as it is: in a 1250 wide window area
  (a 13 or 14 inch laptop) the side diver is at least 240 tall and the
  rear tile at least 300 wide, which is about today's size at its best
  (260 and 340); in a 1700 wide one the side diver is at least 375 tall
  and the rear tile at least 480 wide, close to one and a half times
  today's. Tightening the viewport is what makes the laptop case bigger
  than today, so the builder measures it and tightens it as far as every
  pose allows.
- **Sliders:** Arms and Knees sit under the side view (as decided on
  2026-11-29); Cylinder height sits under the rear view when there is a
  back cylinder; Time in the dive runs under both, with the clock, depth
  and, at the opening moment, the words "safety stop".
- **Try-out line:** "Try-out: nothing is saved to the dive." (From your
  gear: "nothing is saved.")
- Dragging works as today: lead and test items to another pocket on the
  side view, across the spine on the rear view.
- **Each gauge shows its force** after its reading: "Slightly feet-heavy
  0.74 kg·m" under the side view, "Rolls left 0.18 kg·m" under the
  rear view, in lb·ft for a diver who weighs in pounds (Eric,
  2026-12-01: the forces were only in the Level me list).

### Chips and rear labels

- One threshold decides what is named on either diver:
  `TrimFigure.minChipKg` (0.2 kg in water), moved to a shared constant.
  Lead and test items are always named, whatever they weigh.
- The side view's chips are as today.
- The rear view labels **only pieces that pass the threshold**. The label
  engine built in this PR stays: a column at each edge, leaders that do
  not cross, labels that never overlap, the weight never clipped, system
  text size and reading direction.
- When any piece is left unnamed, a muted line in the tile says how many
  ("6 light items not shown"). They are still drawn as marks.
- **No left and right totals** (decided on 2026-11-29: weight either side
  ignores how far out it sits, so totals can point the wrong way). The
  mockups showed totals; they are dropped.

### Selection

- Tapping a row in the panel selects that piece: it is highlighted
  wherever it is shown, that is its chip on the side view and its mark on
  the rear view. A piece with no chip or mark (light gear, centred gear on
  the rear view, a weight at zero) highlights only its row.
- Tapping a chip or a mark selects that piece and highlights its row. In
  the wide layout the panel scrolls to the row; in the narrower layouts
  nothing scrolls, so the diver stays under the finger.
- The drawn artwork itself is not hit-tested: chips and marks are the
  targets, as today.
- Tapping empty stage, or the selected thing again, clears the selection.
- **A tap no longer cycles a piece's side.** The side is set with the
  row's Side control, or by dragging across the spine on the rear view.

### The panel

A column about 360 wide at the right, scrolling on its own. Sections, in
order: Rig (From your gear only), Weights, Gear. Section titles are plain
headings with a rule between sections, not cards inside the panel.

**Rig (From your gear).** The shared rig, still edited here (decided on
2026-11-29), laid out compactly:

- Equipment: Use set, Add gear, and the gear chips, as today.
- Cylinders: each a dropdown as wide as its longest choice needs, with
  remove; Add cylinder.
- Water: the three-way switch.
- Body: weight, height (cm, or ft and in) and body fat as short number
  fields on one wrapping line, each with its unit and a visible label; the
  body fat estimate, BMI and "save to profile" stay, in small type under
  the line.
- Dive: depth and bottom time as two short number fields ("60 ft for 45
  min") in place of the two sliders, with the sliders' bounds.
- With no cylinder, the stage shows "Add a cylinder to see your trim" and
  the Weights and Gear sections wait, as today.

**Weights** (was "Your lead"). The header gives the total and, From your
gear, the suggested total ("You need about 6.0 kg").

Each weight is a row of two lines:

- Line 1: its name (the label, else its type), a **typed weight field**
  with the unit, and remove.
- Line 2: **Carried in** (the pocket dropdown) and, for a pocket with
  sides, **Side**: a three-way switch Left | Split | Right.
- Each control keeps a visible label (decided on 2026-11-29), in a compact
  form.
- No plus and minus buttons.

The weight field:

- Shows the weight in the diver's unit to one decimal.
- Applies on every valid keystroke, so the diver moves as it is typed.
- Accepts the locale's decimal separator (the repo's `NumberField` and
  number parsing).
- An empty or unparsable entry leaves the last valid weight in the model
  and marks the field as an error; leaving the field restores the last
  valid text.
- Never negative; at most 50 kg (110 lbs) a row.
- A change made elsewhere (a drag, Apply, Reset) updates the text unless
  the field has focus and already parses to that weight.

With no weights, the section says so in one line above Add weight.

**Gear** (was "Gear on this rig"). One row per item that is not a weight
row:

- Line 1: its name, and "sinks 0.8 lbs" or "floats 1.9 lbs" (the words,
  with a colour as a second cue only).
- Line 2: where it is worn. Gear on a spot with sides gets a two-way Side
  switch, Left | Right (gear is never split, as decided on 2026-11-29).
  Test items get Carried in, Side and remove, as weights do. Cylinders
  show where they are.
- Items under the threshold collapse into one row ("6 more light
  items") that opens in place.
- **Try an item** opens a compact inline form: a name field that takes
  the room and a short weight field.

Long names end in an ellipsis with the full name as a tooltip.

### Level me

- Opens a popover anchored to the button (a bottom sheet on a phone).
- Its header repeats the verdict and gives the moments ("Pitch 0.74 kg m,
  roll -0.18 kg m"), which leave the page body.
- Lists the fixes `suggestTrimFixes` returns, each with its "Then" line.
- **Apply** on less lead, cylinder height, move lead and move lead across.
  A fins suggestion is advice, with no Apply.
- Apply changes the try-out exactly as the fix was computed: after it, the
  controller's result is the fix's own `result`. The suggestion and its
  application share one transformation of the scene, so they cannot
  drift.
- **What Apply does to the Weights rows.** A row holds one pocket and one
  of Left, Split or Right, so a lead move is written back as rows:
  - Only rows the fix touches change.
  - Lead landing on a pocket and side that already has a row is added to
    that row; otherwise a row is added, named for its pocket.
  - A row the move leaves uneven (a Split row with a kilo moved across)
    becomes two rows of the same name, Left and Right.
  - A row left at zero is removed.
  - The total changes only for "less lead".
  Repeated Apply therefore merges into existing rows where it can and
  never leaves a pile of empty ones.
- After Apply the list is recomputed in place; when nothing is left it
  says the diver is level.
- Apply is a try-out change like any other: Reset undoes it and nothing is
  saved.

### Narrower layouts

- **Medium, 600 to 1099:** one scroll: the bar pinned, then the two
  divers side by side at their full size with their gauges and sliders,
  then the sections, Weights and Gear side by side from 640. Nothing
  scrolls inside the divers. (First built with the divers pinned in a
  share of the height; on a real rig at a laptop's width that box cut the
  divers off and scrolled inside itself, so Eric saw half a diver and no
  pitch gauge. 2026-12-01.)
- **Phone, under 600:** the bar (pinned); the side view; Arms and Knees;
  the rear view; Cylinder height and Time; then Rig, Weights, Gear. The
  page scrolls as one.
- No width has a maximum content width.

### States

Loading, a failed model, a missing dive and "cannot model this dive" show
in the stage's place with the wording they have today. The bar and, From
your gear, the Rig section stay usable.

## What changes from the two-starts design (2026-11-29)

- Sections were titled cards in one column; they are now a stage and a
  panel.
- The weight had steppers; it is now a typed field.
- "Your lead" is now "Weights"; "Gear on this rig" is "Gear".
- Side was a dropdown with "Split evenly"; it is a switch with "Split".
- One-tap fixes were a non-goal ("later, if wanted"); Apply is now in.
- A tap on a chip cycled its side; it now selects.
- The verdict and moments had their own Trim card; the verdict is in the
  bar and the moments in the Level me popover.
- Depth and bottom time were sliders; they are typed fields.
- The page opened in the Planning detail pane; it is now a full-window
  page.
- Kept: one page with two starts; one row per weight with labelled Weight,
  Carried in and Side; the shared rig edited on this page; each view's own
  gauge; no weight totals; pose sliders under the side view; lead and test
  items move, gear only swaps sides, cylinders stay.

## Decisions by Eric (2026-12-01)

- The page is for working the rig first.
- Diver with a side panel.
- A real rear view beside the side view.
- Proceed with the detailed mockup as shown (see the calls below for
  where this document departs from it).
- Level me changes only the try-out, never a dive.
- Folded into PR #5250.
- The calculator opens as its own full-window page.

## Calls made for Eric to check

- **No left and right totals.** The mockup showed them; the 2026-11-29
  decision and its reason stand.
- **Gauges under each view**, not in the bar as the mockup drew them; the
  bar carries the verdict in words.
- **Phone order** puts Arms and Knees straight under the side view, ahead
  of the rear view (the mockup had them after both).
- **A tap selects instead of cycling the side.**
- **"Split"** is the middle of the Side switch (the mockup said "Both";
  2026-11-29 chose "Split evenly" because "Both" read badly).
- **The threshold for naming a piece is 0.2 kg in water**, the side view's
  existing one (the mockup said 0.1 lbs).
- **Rig sits first in the panel** From your gear, since a cylinder is
  needed before anything shows.
- **Depth and bottom time become typed fields** on this page.
- **Reset stays immediate**, with no confirmation.
- **PR #5250 is kept and retitled**, closing both issues, rather than
  closed and reopened from the same branch: its review history and the
  two completed review rounds stay with the work.
- **The Weight Calculator** gets the same short body fields; nothing else
  on it changes.
- **Dark-mode visibility comes from a rim on pieces that blend in**, the
  gear figure's rule, not from the lighter backdrop the mockup drew.
- **Apply writes lead moves back as rows:** merged into a row at the same
  pocket and side where there is one, else a new row; an uneven Split row
  becomes Left and Right rows; a row at zero is removed.
- **Selection targets are chips and marks**, not the drawn artwork.
- **A tile is only as tall as its diver needs**; it is not stretched to
  the window's height.
- **In the medium layout the two divers stay pinned** while the sections
  scroll under them.

## Left to the builder

- Which of the palette's guaranteed surfaces a tile uses, and how the rim
  is drawn.
- The exact breakpoints near the ones given, the panel's width, the tile
  split near three to two, and the tiles' minimum and maximum heights,
  within the sizes the stage section says to hold.
- The compact form of each control's label.
- How selection is held (view state or controller) and how the panel
  scrolls to a row.
- How `RigComposer` takes a compact layout without changing the Weight
  Calculator's other content.
- Keys, file split and test names.

## As built (2026-12-01)

Calls made while building, for Eric to check:

- **The side diver is not bigger on a laptop.** Measured across every pose
  at full tilt, the side view's artwork reaches -103 to 397 of a viewport
  that runs -130 to 420, so narrowing it would gain about 6 percent once a
  margin is kept, and its height already runs past the viewport for a
  hand-held piece. The viewport stays as it was. In a 1250 wide window the
  side diver is about 245 tall, today's size; in a 1700 wide one it clears
  375.
- **Both divers share one surface**, a single tinted panel with the side
  view three parts wide and the rear view two, rather than two separate
  tiles: two tiles sized by their own content stood at different heights.
- **Level me opens a list under the bar**, at the end where the button is,
  rather than a menu attached to the button: a menu closes on any tap in
  it, and Apply has to leave the list open showing what would help next.
  On a phone it is a bottom sheet.
- **A weight that does not read is marked red with no message.** A
  sentence does not fit a field that holds four characters, and the last
  good weight comes back when the field is left.
- **The Weight Calculator keeps its depth and time sliders.** Only the Trim
  Calculator's rig block has them as typed fields; the Weight Calculator's
  page builds its own sliders, and the design said nothing else there
  changes.
- **The body fields are 148 wide, two to a line in the panel**, not three:
  they keep their existing labels ("Body Weight (optional)"), which a
  narrower field cuts short. The save-to-profile button sits beside the
  weight field instead of inside it, and the body fat estimate moved to a
  line under the fields.
- **The try-out line reads "Try-out: nothing is saved." in both starts.**
- **"For the safety-stop check..." stays**, under the stage, in both
  starts.
- **A rear-view mark can be picked only when it can be dragged** (a piece on
  a pocket with sides). A cylinder is picked from its row or its side-view
  chip.
- **Reset is enabled only when something changed.** A gear side put back by
  hand still counts as changed.
- **The old card page's behaviour tests were kept** and pointed at the
  workbench (`trim_workbench_behaviour_test.dart`); the ones about cards,
  steppers and tap-to-cycle went with them.
