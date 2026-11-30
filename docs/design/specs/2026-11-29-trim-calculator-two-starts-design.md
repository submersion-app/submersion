# Trim Calculator: two starts (design)

Issue #5028, PR #5031. Follows `2026-11-25-trim-figure-design.md` sections
15 and 16, which this replaces where they differ.

## Why

Eric's review of the calculator as built: it was not clear what the page is
for or why a dive is linked; the equipment section was confusing; the
position dropdown did not say what it was for; the left and right controls
were unintuitive; "Both" made no sense for gear; gear should not move; the
view from behind was hard to read and hard to see in dark mode; and on a
phone the pose sliders were too far from the figure to watch the diver move.

The page did three jobs (show a logged rig's trim, a sandbox, suggestions)
without saying so, and its controls exposed the model's internals (spots,
sides, Split) instead of what a diver asks.

## Goals

- Serve both jobs Eric named: **checking how I trimmed on a dive** and
  **planning my weighting** before a dive.
- Say on the page which job it is doing and where the rig came from.
- Let a diver set each weight with controls that say what they set: how
  much, which pocket, which side.
- Show roll as a picture a diver recognises.
- Keep the diver in sight while posing it, on a phone too.

## Non-goals

- Saving a planned rig, or writing lead changes back to a dive.
- Keeping the shared rig across app restarts (it lives for the app's run).
- Moving gear or cylinders to other spots.
- Applying a "What would level you" fix with one tap (later, if wanted).

## Anti-goals

- Controls that name the model's internals rather than the diver's gear.
- A page that needs reading to know what it is showing.

## Approaches considered

1. **Split by job:** planning trim inside the Weight Calculator, dive trim
   from the dive page, no Trim Calculator tile. Each page explains itself,
   but trim lives in two places.
2. **One page, two starts (chosen by Eric):** one Trim Calculator with
   From your gear and From a dive. Trim stays in one place; the switch has
   to say what each start is.
3. **Dive review only:** smallest; planning waits.

## The page, top to bottom (approved mockup, 2026-11-29)

1. **Start switch:** From your gear | From a dive.
2. **Your rig card.**
   - From your gear: the rig is **edited right here**, with the Weight
     Calculator's own rig controls (equipment set and gear, cylinders,
     water, body, depth and bottom time), and it is the same rig the
     Weight Calculator shows: a change on either page is on the other.
     The moment checked is the safety stop of that planned dive, with
     cylinders at the default reserve. With no cylinder yet, the rest of
     the page waits under "Add a cylinder to see your trim".
   - From a dive: the dive's number and site, where it is, the date and
     entry time, and Change dive.
   - Reset sits in this card's header in both starts.
3. **Your lead:** one row per weight, named (the weight's label, else its
   type: Integrated weights, Trim weights). Under the name, three
   **labelled** controls, in place of the old unlabelled dropdown and
   Left / Both / Right toggle:
   - **Weight:** the amount, with steppers (0.5 kg, or 1 lb for a diver
     who weighs in pounds).
   - **Carried in:** the pocket (Hip pockets, Trim pockets, Belt,
     Backplate, Ankles, and the rest a lead weight can sit in).
   - **Side:** Left, Right, or Split evenly; shown only for a pocket with
     sides.
   "Add a weight" adds a row; a row can be removed. The card's header gives
   the total and, From your gear, the Weight Calculator's suggested total
   ("you need about 6 kg"). From a dive, the rows start as the dive's logged
   weights.
4. **Your diver:** the side view with the **pitch gauge** under it (its
   reading, such as "Slightly feet-heavy", from head-heavy to feet-heavy),
   then the Arms and Knees sliders (every width); then the rear view with
   the **roll gauge** under it ("Rolls left", from left to right). Each
   picture carries its own reading, captioned the same way.
5. **Trim:** the overall verdict and the moments, then What would level you
   when there is a fix.
6. **Gear on this rig:** every other item as worn, each saying whether it
   sinks or floats. Gear on a spot with sides swaps between Left and Right
   only (never split, never moved), with a labelled Side control like the
   lead's. Cylinders show where they are, with no controls; Cylinder
   height (a back cylinder on its band) and the time slider stay with the
   rig. Test items are added here (name, weight, pocket) and can be
   removed.

Wide windows keep the layout of section 16: the two views side by side,
and the short cards in two columns with the long ones full width.

## The rear view

The diver as a buddy behind them sees them: legs bent in a frog kick with
the fins raised to the sides, the cylinder on the back, the head beyond,
leaning toward the heavy side (the lean pictures the pull, as before).
Lead is drawn at its pockets with its weight; the roll gauge sits under it.
No Left and Right totals: kilos either side ignore how far out each weight
sits, so they could point the wrong way. Colours come from roles that read on a dark card (onSurface at
reduced strength for the body and fins), not a container role. Lead can be
dragged across the spine to the other side; gear only swaps sides.

## Decisions by Eric (2026-11-29)

- One page, two starts.
- One row per weight, with labelled fields (Weight, Carried in, Side), not
  a pocket grid.
- The Weight Calculator and From your gear share one rig, set up on either
  page.
- The page always opens on From your gear; the dive page's Check trim (a
  link with `?dive=<id>`) opens From a dive on that dive.
- From your gear, the rig is edited on the Trim page itself, with the
  Weight Calculator's rig controls, not only summarised there.
- The rear silhouette for roll.
- Lead and test items move; gear only swaps sides; cylinders stay.
- Pose sliders under the side view.
- Each view carries its own gauge: pitch under the side view, roll under
  the rear view; no weight totals under either.
- Sections as titled cards; the dive header names the site, place, date
  and entry time; Reset in the header.

## Calls made for Eric to check

- **How the rig is shared:** the Weight Calculator's rig (today state
  inside its page) moves into a provider both pages read and write.
- **Test items** live in Gear on this rig, as the mockup did not place
  them.
- **First lead From your gear:** one row per entry of the rig's equipment
  set's weight presets, by their type and side; with none, one row of the
  suggested total in the hip pockets, split evenly.
- **From a dive, the lead rows** are the calculator's own copy: changing
  one never changes the dive.
- **Ballast built into gear** (a weighted backplate, a weighted cylinder
  adapter, bolt-on trim blocks) is gear: it is listed in Gear on this rig
  and cannot move. The first lead row From your gear holds the suggested
  total less that ballast, so it is not counted twice.
- **Where edits live:** lead rows, test items and pose are the Trim page's
  own state, not the shared rig (the Weight Calculator has no lead rows).
  Each start keeps its own edits for the app's run. Choosing another
  equipment set seeds the lead rows again. Reset clears the trim edits
  only, never the shared rig.
- **The side view** keeps dragging lead and test items to another pocket.
  A tap changes the side under the same rules as the Side control: lead
  Left, Right, Split; gear only swaps; cylinders do not move. The side
  view, the rear view and the lead rows always show the same state.
- **Time From your gear:** the planned dive (the Weight Calculator's depth
  and bottom time) can be scrubbed as a logged dive can; it opens at the
  safety stop.

## Left to the builder

- The order of the pockets in Carried in.
- How a logged weight of mixed or no type maps to a pocket (the waist, as
  the scene builder places it today).
- Keys, file split and test names.

## As built (2026-11-29)

Calls made while building, for Eric to check:

- **Trim and Gear on this rig run full width** below Your lead and Your
  diver on a desktop, and the gear rows set themselves in two columns from
  640 logical pixels. A long rig would otherwise leave one column far
  taller than the other.
- **What would level you sits inside the Trim card**, under the verdict
  and moments, rather than in a card of its own: it reads as the answer to
  the verdict above it.
- **The pocket spread on the rear view** (how far a sided pocket sits from
  the spine) was lowered to 0.25 of the silhouette's half width as the
  drawing took shape, so a split weight and a one-sided weight read apart
  at phone width.
- **The old Weights and gear list stayed until its replacements were in**
  (Your lead and Gear on this rig), then was deleted with its strings.
