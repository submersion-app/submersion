# Planning & Calculators

Submersion's Planning area gathers the tools you use before a dive: a full dive
planner with saved plans, seven gas calculators, a gas blender with four fill
calculators, a weight calculator, a trim calculator, a surface-interval tool,
two live clocks for flying after diving and your current oxygen load, and a
unit converter. Everything runs on your
device with no account or connection.

> [!NOTE]
> **Where to find it:** **Planning** in the navigation. The list starts with the
> **Dive Planner** and your three most recent saved plans, then the **Tools**.
> On a tablet or computer, tools open beside the list; the Dive Planner, Gas
> Calculators, Gas blender and Trim Calculator take the whole window.

> [!WARNING]
> These tools are for planning purposes only. Always verify their numbers
> against your training and dive on a dive computer. The decompression figures
> come from a software model (Bühlmann ZH-L16C with gradient factors) and can
> differ from what your computer shows.

<!-- screenshot: images/planning/hub.png: the Planning list with the dive planner, saved plans and tools -->

| Tool | What it answers |
|------|-----------------|
| **Dive Planner** | What does this whole dive look like: depths, gases, deco, gas use, and what if it goes wrong? |
| **Gas Calculators** | What is my MOD, best mix, RMV, gas use, reserve, narcotic depth or gas density? |
| **Gas blender** | How do I blend trimix or nitrox, what is in my cylinder after a top-up, and what does transfilling give me? |
| **Weight Calculator** | How much lead should I carry, and where? |
| **Trim Calculator** | Do my lead and gear leave me level, head-heavy or feet-heavy? |
| **Surface Interval** | How long must I wait before my next dive? |
| **Flying after diving** | When can I fly? |
| **Current CNS/OTU load** | How much oxygen exposure am I still carrying? |
| **Unit converter** | What is this depth, pressure, cylinder size or gas rate in the other units? |

---

## Dive Planner

The dive planner builds a whole dive: you set the depths and times you intend,
choose your cylinders, and Submersion computes the ascent and every
decompression stop, then shows your runtime, gas use, oxygen exposure, and
what happens if the dive goes deeper, longer, or loses a gas.

**Dive Planner** opens on a new, blank plan, whether you tap it under
**Planning**, on the Home screen's **Quick Actions** or as a shortcut in the
navigation bar. A plan you have not saved yet, such as one the Deco
Calculator's **Add to Planner** sent over, or one with changes you have not
saved, stays open instead, so nothing is lost; save it, or clear it with
**Reset Plan**. A plan opened from a logged dive, from its Compare page or with
**Rebuild in planner**, is the exception: it is discarded when you leave the
planner, so save it first if you want to keep it. To open a plan you
saved, pick it from your recent plans under **Dive Planner** or from **Saved
plans**.

<!-- screenshot: images/planning/dive-planner.png: dive planner with editor, chart and results -->

### Layout

On a wide screen the planner shows three panes side by side: the editor on the
left, the profile chart in the middle, and the results on the right. Either side
pane can be collapsed. On a phone the chart sits on top, with **Cylinders**,
**Plan**, **Setup** and **Results** below it, and a button to view the chart full
screen. The full-screen chart hides the app's navigation and the phone's status
bar; turn the phone sideways and the chart takes the whole height, with the back
button beside it.

The top bar shows the plan's name (tap it to rename) and a mode chip. Tap the
chip to switch between open circuit (OC), closed-circuit rebreather (CCR), and
semi-closed rebreathers (SCR and pSCR). On wider screens, chips for the gradient
factors and altitude jump straight to the matching settings.

### Cylinders

Under **Cylinders**, **Add Cylinder** opens a cylinder with a **Name**, **Volume (L)**,
**Start (bar)**, **O₂ %** and **He %**. Switch on **Also used as travel gas** for
a cylinder you breathe on the way down, and on a rebreather plan tick
**Diluent** for the loop's diluent; every other cylinder is bailout. You do not
pick a role: the planner works out back gas, deco and stage cylinders from the
gas and how it is used. **Saved cylinders** keeps cylinders you reuse from plan
to plan.

When the diluent of a CCR plan is also your bailout, as with a shared
diluent/bailout cylinder on a sidemount rebreather or a bailout stage plugged
in as offboard diluent, tick **Also usable as bailout** under **Diluent**. The
option is not offered on semi-closed plans, where the diluent is the supply gas
breathed down through the whole dive. The worst-case
bailout then counts that cylinder, less the gas the loop took from it on the
way down, and the list shows it as **Diluent / Bailout**. If the cylinder also
feeds your drysuit, enter a correspondingly lower start pressure.

A new plan starts with one 11.1 L cylinder at 200 bar on air.

### Start time and site

**Dive details** (above the cylinders) holds the dive's name, its **Start**, the
**Surface interval** and its **Site**. Start and site are optional. On a
series of dives, a dive's start and its surface interval set each other:
change the interval and the start follows, or set the start and the interval
is measured from the end of the dive before. Whichever you set last holds
when an earlier dive gets longer or shorter. A later dive's start can be set
once the first dive has one, or follows a logged dive.

The planner doesn't use the site; the planned dive you create from the plan
takes it, with the start time (or now, if there is none).

With a keyboard, Alt+Left and Alt+Right move to the previous and next dive of
a series, except while you are typing in a field.

### Building the profile

Under **Dive Segments**, each segment is a point you want to reach: a
**Depth (m)**, a **Duration (min)**, and the **Cylinder / Gas** you breathe there. The
planner shows whether each one is a descent, a level stretch or an ascent, and
you can drag segments into a new order. You only describe the part of the dive
you choose; the ascent and the decompression stops are always computed.

A segment that changes depth spreads that change over its whole duration. To
travel at your plan's rate instead, tick **Descend at …** (or **Ascend at …**)
in the segment editor: the rate it names is the plan's descent or ascent rate,
and the rest of the duration is spent at the target depth. The line at the top
of the editor shows the split, for example *Descent 0m → 60m at 22m/min
(2:44 min), then 26:16 min at 60m*. A duration too short for the travel is
stretched to the travel time.

You can also edit on the chart: drag a point to move it, double-tap to add one,
and right-click (or long press) for a gas menu. With a point selected, the arrow
keys change its depth (up and down) or its time by a minute (left and right),
and Delete removes it.

To pin a note to the profile, such as where to drop a stage, a junction or
where to turn, right-click (or long press) the chart away from a point. The
note takes a short **Tag** (up to 24 characters, shown on the chart), an
optional icon and **Description**, and its **Runtime (min)** and **Depth**,
which start where you clicked. Tap a note to edit or delete it. A note stays
at its time and depth when you change the plan, never changes the plan's
numbers, and is saved and exported with the plan. The **Notes** group of the
plan settings lists them all and adds one at the end of the profile. A
locked plan shows its notes but does not edit them.

When you edit a segment that holds time at its depth (a level stretch, or a
descent or ascent with **Use configured rate**), the editor shows the longest
duration it can take before a gas limit is reached, for example *Max. 37 min
(reserve, Tx 18/45)*, and **Apply** puts it in the duration field. The whole
plan is recomputed for every minute it tries, so the segments after this one,
the extra decompression and, on a rebreather, the worst-case bailout all count.
The limits are the reserve at the end of the dive, the minimum gas and, if you
set a turn rule, the turn pressure as you leave the bottom, and on a rebreather
the reserve in every bailout cylinder. CNS, OTU, ESOT and a new decompression
obligation do not shorten it; they are listed as a note. On a multi-level dive,
open the segment you want to extend. If the duration you entered is already
too long, the hint turns into a warning with the shorter maximum, *Too long:
max. 11 min (bailout reserve, Bailout)*, and **Apply** shortens the field to
it. Only when even one minute breaks a limit, because the limit is broken
elsewhere in the plan, does the editor just name it.

For a quick start, choose **Quick Plan** from the menu: give a depth (5 to 150
m, default 18) and a bottom time (up to 120 minutes, default 45), and it
replaces the segments with a simple square dive. Each box shows the values it
takes, and **Create** stays off until both boxes hold one of them. The bottom
time counts from leaving the surface to the start of the ascent, the descent
included, the way the logbook and the dive tables count it, so it is at least
the descent plus a minute at depth. When a very slow descent makes that more
than 120 minutes, the limit rises with it. Quick Plan takes the place of the
former Deco Calculator: for one depth on one gas, the planner then shows the
no-stop time or the stops the dive needs. **Plan as DPV mission** instead builds
the profile from a scooter route.

In **Results**, look below **Gas Consumption** for **Tissue Loading**.
It starts at the end of the deepest part of the plan. The outlined bar marks
the compartment leading GF99 at the displayed depth. SurfGF uses the same
16 compartments at surface pressure.
Move the chart cursor to inspect the nearest sample, including during ascent
and stops. In **Bailout** view the default reading is at the failure point, the
samples follow the displayed open-circuit ascent, and the line above the bars
says **Bailout** at any time you choose. Check the time and depth there,
especially before bailout where samples can be farther apart. On any screen,
drag the slider below the bars or focus it and use the arrow keys, one sample
at a time. The reset arrow returns to bottom time or the bailout point. With a
contingency such as **+5m** selected, the readings are that dive's, and its
name leads the line above the bars.

### Cave and overhead dives

On open circuit, **Plan as overhead dive** plans a cave or overhead dive with
the team's turn rule. The segments you enter are the way in; the planner adds
the exit back to the entrance, then the ascent and its stops as for any plan.
Where the way in slopes down from the entrance, the exit swims that slope back
up as long as it took on the way in, never faster than the ascent rate. When
the ascent owes a stop, the exit follows the slope only down to the deepest
stop, and the ascent with its stops continues from there.
It is not offered on a rebreather or together with a DPV mission.

The **Overhead** section holds the rest:

- **Team**: you, with your back gas, and any buddies you add, each with an RMV
  at work, a back-gas size (doubles and sidemount: the total of both
  cylinders), a start pressure and a reserve. Enter your own doubles or
  sidemount pair the same way, as one cylinder with the total volume.
  Without buddies the dive is planned solo.
- **Team pace**: the slowest diver's swim speed, which only counts where a
  passage has a current.

You enter the route in the segment list, in the order you dive it:

- **Segment**: besides depth and time, a **Compass heading** and a **Current**
  where you know them. Left empty, the heading stays as before; a turn is
  simply a segment with another heading. The current is **Against me** or
  **With me**, the way you swim that segment, and applies to the segments after
  it until you change it or choose **No current**. The planner turns it round
  on the way back. Values taken over from before are greyed.
- **T reached**: add it when you arrive at a junction, and name it. A name
  already used means you are back at that T by another passage: this closes a
  loop.
- **Starts at**: a segment carries on from the last point, or starts at a T you
  reached earlier, to plan another passage from there. The planner adds the way
  back to that T as a grey line with its time, which you cannot edit.

After a T the current can be different. The planner suggests the one you first
reached that T with and asks you to **Check the current**: confirm it with
**Confirm**, or edit the segment. The result says how many are still to check.

Drag a segment or a T to move it; each moves alone. A segment cannot go before
the T it starts at. Deleting a segment keeps the T after it, and deleting a T
asks first when segments start at it.

The way back always leads through passages dived on this dive, and takes the one
that needs the least gas: a longer passage at 10 m can need less than a short one
at 40 m. Until you enter the same T again, a loop is not closed and the way back
leads through all of it. The last climb to the surface counts at the ascent rate,
also when that passage was dropped down faster. Once a segment starts at an
earlier T, waypoints are edited in the segment list; the chart then only shows
the profile.

Plans made before this change are converted when you open them. Where one ended
with a way back to a T that the exit does not pass, a segment of 0 minutes at
that T keeps it. A device with an older version of the app opens a plan that comes
back to a T at the entrance as plain segments, without its overhead settings;
do not save it there.

The result shows when the team turns, each diver's pressure at the start, the
turn and the worst case: the gas above the reserve against the gas needed to
get yourself and a partner out under stress, from every point up to the turn.
The turn rule comes from **Contingencies**; the stress factor (stressed RMV
over RMV at work) and the problem-solving time from **Gas options**. Back gas
in an overhead has no minimum gas, since there is no direct ascent; its turn
pressure is the team's. A current that is as fast as the team pace, a plan
that goes past the turn point, or a worst case that falls short is flagged in
red. **Assumptions & formulas** shows every input and formula used, the
current you gave each passage among them. A route sketch draws the passages,
to scale when every passage has a heading and each circuit closes on its
junction; when one does not, the passage is bent to meet it and a line under
the sketch says why it is schematic. The slate PDF carries the team table, the
sketch and the assumptions. The cross
in the sketch is the turn: where the team turns back, at the latest where the
turn rule leaves just enough gas to get everyone out. A line under the sketch
says so, and says in red when the plan goes on past it. The decompression
schedule marks the same points in time: a short line with its runtime under
the schedule line it falls in, for every T and change of direction the team passes on
the way in and on the way out, and for the turn.

### Plan settings

**Plan Settings** (the **Setup** tab on a phone) holds the settings for the whole
dive:

| Group | Settings |
|-------|----------|
| **Decompression** | **GF Low** and **GF High** (10 to 100; a new plan starts from your settings, 50/85 by default), the **Last stop** depth (3, 4, 5 or 6 m), and **Air breaks** for long oxygen stops. On a rebreather plan also **Bailout GF Low** and **Bailout GF High** for the open-circuit bailout; leave them empty to follow your settings. Entering a low above the high raises the high with it, and a high below the low brings the low down. Neither goes below the plan's GF Low: a pair that would is raised to it, and a note says so |
| **Rates** | **Descent rate** 18 m/min, **Ascent rate** 9 m/min, slower rates between and at shallow stops, and a **Final ascent rate (last 3 m)** of 1 m/min |
| **Gas** | **Bottom RMV** (15 L/min, with an offer to use your logged average), **Reserve** (50 bar, or 500 psi), and **Gas options**: deco RMV, a stress factor and problem-solving time for minimum-gas sums and the rebreather bailout, the ppO₂ limits, and whether to treat oxygen as narcotic for this plan. The **RMV factor**, for sharing gas with a buddy, shows on open-circuit plans; in a series it also shows on a rebreather dive whose value another dive would take |
| **Environment** | Altitude, **Water type** (salt, fresh, or a custom salinity), and **Treat O₂ as narcotic**, which here changes your setting for every plan and calculator (the switch under **Gas options** applies to this plan only) |
| **CCR** | Low and high setpoints (0.7 and 1.3 bar from your settings) and the depth to switch between them (10 m) |
| **SCR** | **Injection rate** and **VO₂** (12 and 1.3 L/min from your settings; leave a box empty to follow them), with the loop oxygen they give at that VO₂, at rest and at hard work |
| **pSCR** | The pSCR ratio and **VO₂** (0.72 L/min from your settings), with the loop's ppO₂ drop at the plan's bottom RMV |
| **Contingencies** | **Extra depth** (5 m), **Extra minutes** (5), and a **Turn pressure rule**: none, all usable, halves, thirds, quarters, sixths or custom (quarters and sixths turn after a quarter or a sixth of the usable gas, for overhead dives planned more conservatively than thirds). The turn rule shows on open-circuit plans; in a series it also shows on a rebreather dive whose value another dive would take |
| **Gear & Weights** | The gear for the dive and a predicted lead weight; see [Weight Planner](weight-planner.md) |
| **Notes** | The notes pinned to the profile, in runtime order; tap one to edit it, or **Add note** |

> [!NOTE]
> A lower gradient factor is more conservative. See the [Glossary](glossary.md)
> for gradient factors, RMV, ppO₂ and the other terms used here.

On a series of dives, the first dive's settings are the series'. Changing
**Decompression**, **Rates**, **Gas**, **Environment** or **Contingencies** on
the first dive changes them on every later dive that hasn't set its own.
Changing one on a later dive makes it that dive's own, and the section says
**This dive only**, with **Reset to series** and **Apply to all dives**. CCR,
SCR, pSCR and Gear & Weights are always each dive's own.

Cylinders work the same way: a later dive takes the first dive's cylinders and gases
until you change its own. A cylinder starts with what was left in it after the
dive before only while it is the same cylinder, the same size and gas; a
different cylinder starts full. A pressure you fill or type stays.

### Reading the results

The results pane leads with **Runtime**, **NDL** (or **TTS** once the dive needs
decompression), **CNS** and the number of **Warnings**, and the same figures sit
as chips under the chart. The chart draws the ceiling, gas switches and stops,
and the deco zone when **Deco zone** is switched on under **Settings >
Appearance > Chart presets > Default**, or in the chart
options on a dive's own page in the dive log.

With a mouse, the views of a plan point at the same moment: hovering a segment
or a line of the decompression schedule shades its stretch on the chart and
lights the rows it overlaps; hovering the chart lights the segment and the
schedule line it falls in; and on a cave plan, a passage in the route sketch
lights while its time is hovered, and hovering it shades when it is swum. On
a cave plan, a segment or a grey way-back line stands for every time the team is
in its passage: hovering it also shades the way back and the exit through
that passage, and hovering those lights it. On a touch screen, tap a segment, a schedule line or a passage to hold that
moment across the views, also on the other tabs of a phone; tap it again, or
an empty spot of the sketch, to let go.

- **Decompression Schedule** lists each stop's depth, duration, runtime and gas,
  or "No decompression required". Tap a stop to set a minimum time for it.
  "Deco zone from" gives the depth where the ascent starts to decompress you,
  usually well below the first stop.
- **Gas Consumption** shows, for each cylinder, the gas used, the pressure left at
  the end, the turn pressure and the minimum gas.
  On a semi-closed loop the supply is charged at what the loop draws: the
  injection rate on SCR, and your RMV scaled by the pSCR ratio on pSCR.
- **Bailout (open circuit)**, on a CCR plan, works out the worst-case bailout:
  when it happens, how long the ascent takes, and whether your bailout gas
  covers it. **Required** is what that ascent breathes, **Usable** what your
  bailout cylinders hold above the reserve, and **total** their full content.
  Each bailout cylinder must keep the reserve on its own: one that ends below
  it is marked red and raises a warning, even when the sum would do.
  The bailout starts with your **problem-solving time**, held at the depth
  where the loop fails on the richest bailout gas that stays within your
  working ppO₂ there (a deco gas only allowed at the deco limit waits for
  the ascent), and only then ascends. Its gas is charged in phases from the moment the loop
  fails: the hypercapnia rate while that phase lasts (when it is on), then
  your stressed RMV until the end of the first decompression stop, then your
  deco RMV to the surface. A bailout that owes no stop stays on the stressed
  RMV to the surface. It is calculated at the plan's gradient factors, or at
  the bailout's own when you set them, for this plan under **Decompression** or
  for every plan in [Settings](settings.md#gradient-factors); the section
  names the pair it used. Above the stop table stand the figures to remember:
  the first stop, and the time from the failure to 6 m (20 ft) and to the surface.
  The switch there, such as **GF 50/85 | GF 100/100**, shows the same table and
  figures for an ascent at GF 100/100, to compare the two without changing the
  plan. Only the table changes: the gas check, warnings, chart and slate stay
  with the planned bailout. At 100/100 the worst case can fall on another
  moment of the dive, which is then named above the figures. There is no switch
  when the bailout is planned at 100/100 already. The bailout plans for you alone: the SAC factor for a
  buddy sharing your gas does not apply here. With **Bailout** on, the chart
  shows the bailout ascent itself, and its line is coloured by phase from the
  worst-case point to the surface. A legend under the chart names each phase
  with its rate, and the readout under your cursor names the phase you are on.
- **Contingencies** recompute the dive deeper, longer, and both, and with each
  deco or stage gas lost. Select one to preview it on the chart; every headline
  figure switches to it.
- **Range table** shows the time to surface if you go 3 or 6 m deeper or
  shallower, or 5 or 10 minutes longer or shorter. Red cells are dives you could
  not do as planned.

The planner warns about:

| Warning | When |
|---------|------|
| ppO₂ | Above your working limit (1.4 bar), or critical above your deco limit (1.6 bar) |
| Hypoxic gas | Breathing a gas whose oxygen partial pressure is below 0.16 bar at that depth |
| END | Above your END limit (30 m by default) |
| Gas density | Above 5.2 g/L, or critical above 6.2 g/L |
| CNS | At 80%, or critical at 100% |
| OTU | Above 850 for the day, or above the REPEX limit for the run of consecutive diving days the dive joins (1400 for two days, 2660 for seven) |
| ESOT | Above the DMAC 35 cap for the dive's day in its run of diving days (660 on the first day, 500 on days 2 to 5, 450 after), or a run longer than its highest day allows. A run past 7 days gives a note to see a diving medical advisor rather than a warning |
| Gas supply | A cylinder running empty, a reserve broken, or a cylinder ending below its minimum gas; on a rebreather also a bailout cylinder that the worst-case bailout leaves below the reserve or breathes empty |
| Missing gas | An open-circuit deco dive with no deco gas, or a rebreather deco dive with no bailout gas |
| Bailout gas | A rebreather plan deeper than the maximum operating depth of every bailout gas, or bailout gases that turn hypoxic on the way to the surface. These do not stop a plan being diveable |
| Diluent MOD | A diluent breathed deeper than its maximum operating depth |
| Surface interval | A dive of a series, or one following a logged dive, less than 10 minutes after the dive before |
| Starts before the dive before ends | A start you set that falls before the dive before it ends (critical) |
| Starts owing deco | The tissues carried in from the dive before still have a ceiling when this dive starts (critical) |
| Reverse profile | A dive more than 12 m deeper than the dive before it |

On a series, CNS, OTU and ESOT count the dives before: each dive starts from
what the earlier ones left. A dive with a date also joins the run of consecutive
diving days before it, logged dives included when the series follows one; a
calendar day without a dive starts a new OTU run, and two days without diving
(or with only open-circuit air dives) end the ESOT run.

### Saving, sharing and comparing plans

Tap the save button to keep a plan. The first save asks you to
**Name your plan**, suggesting a name from the site, depth and date. **Saved plans** (in the
planner menu, on the phone's Planning page, and in the wider Planning summary)
lets you open, rename, duplicate, share, import and delete plans. You can use
**Import** even when the list is empty. A `.subplan` received in Files or from
another app opens the same native planner import flow. A deleted plan can be
restored with **Undo** for a few
seconds.

To delete several plans at once, use the **Saved plans** list under
**Planning** (its own page on a phone, the right-hand pane on a tablet or
computer). Tap **Select items** (the checklist button), tap the plans to check
them, then choose **Delete** from the selection bar's menu and confirm. On a
computer, Ctrl-click (Cmd-click on a Mac) also starts a selection and
Shift-click selects a range. Selecting a series deletes the whole series. A
delete from this list cannot be undone.

A plan of several dives saves as one series: saving keeps every dive, and
opening any of them opens the whole series on that dive. In **Saved plans** a
series is one row, with its number of dives (and how many you have dived,
once you have dived any), deepest depth and total runtime, and a line for each
dive that opens the series there and shows what that dive
was dived as. Rename, duplicate, share and delete act on the whole series; link
and unlink act on one dive, from its line. A series can't be compared.

Leaving the planner with unsaved changes to a series, or opening another plan
over unsaved changes, asks whether to **Save**, **Discard** or **Cancel**.

In **Saved plans**, **Compare** puts two or three plans side by side: their
profiles overlaid on one chart, with depth, runtime, TTS, deco and gas use for
each.

From the menu you can also:

- **Export slate (PDF):** a printable slate with the runtime table, the plan's
  notes, gas plan, contingencies, range table and bailout. It is available once the plan has
  at least one segment, since an empty plan has no schedule to print.
- **Export plan file:** a `.subplan` file another Submersion user can import.
  A series goes in one file, without the logged dive it follows, which is in
  your log rather than theirs. Start times go in the file; sites stay out.
- **Reset Plan** or **Delete plan**.

### Plans and logged dives

- **Follow a dive** plans a repetitive dive: pick one of your last 30 dives, and
  the planner starts from the tissue loading that dive left, with the surface
  interval set to the time since it ended, so the plan starts now. A dive that
  ended less than an hour ago gets an hour. The dive needs a recorded profile.
  A plan following a dive saves with it, and reopens from that dive's tissue
  loading, CNS and OTU. **Stop following** takes the logged dive away again.
- **Logged dives in the series bar.** The dives a plan follows lead the bar.
  Tap one to see it in the planner's own layout, read-only: its profile where
  the plan's chart was, its details and cylinders, and in the results what it
  carries into the next dive, its runtime and the warnings its safety review
  found. If the dive was dived from a plan, its schedule, gas and range table
  show **As planned**, and the chart shows the plan beside the dive;
  **Compare with its plan** opens the dive's Compare page. A logged dive has
  no segments or Setup of its own. Tap a planned dive to go back.
- **Rebuild in planner** opens a logged dive in the planner. In the dive's menu
  choose **Compare…**, then **Rebuild in planner...** in the Compare page's
  menu; a dive Compare can't branch, such as a gauge dive, goes straight there.
  The results then compare the plan with what you actually did, and can show the
  original on the chart. A replan is discarded when you leave unless you save
  it.
- **Create planned dives** puts every dive of the plan in your log as a
  planned dive, each at its own start time and site, with its full computed
  profile and gas switches, linked back to the plan. A series with no start
  time asks for the first dive's. Once they are there the menu says **Update
  planned dives**, which rewrites the planned dives in place after you change
  the plan; a dive you have already dived is left alone. It is greyed out
  while your log already matches the plan, and comes back as soon as you
  change a dive, add one, remove one, or edit a planned dive in the log.
  Saving the plan never
  changes your log. A dive you remove from the series is offered for deletion
  from the log the next time you update, if it is still only planned. Nothing
  is written while any dive has critical warnings; the message names it. A
  download from your dive computer on that day or the next fills the planned
  dive in place.
- **Dived dives.** Once a planned dive is dived, by **Mark as logged**, the
  edit page's switch or a download, the planner treats it as what happened.
  Its chip in the series bar becomes the solid diver with the logged dive's
  name or number, and it can no longer be removed from the series. It opens
  as a logged dive, with its details, its plan drawn beside it on the chart,
  and no segments; switch **Actual** to **Plan** to see the plan itself. The
  plan is locked once its dive is dived: you can scroll it and open its
  settings to read them, but not change it, on the chart or anywhere else.
  The open icon in either view's **Dive details** opens the dive in your
  log. A single plan linked to a
  dived dive no longer offers **Create planned dive**; use **Duplicate** in
  **Saved plans** for a copy you can change. The dives after it
  start from what it really left: its tissue loading, CNS, OTU and the gas
  left in each cylinder, from when it really ended, so their times and results
  update. Undo a download and the dive goes back to its plan.
- **Open in dive log** in the plan's menu opens the dive's entry in your log,
  planned or dived. **Open in planner** on a planned dive's banner, and **View
  in planner** in a dived dive's menu, take you back to the plan it came
  from, on that dive. In the saved plans list, tap a dive's **Waiting for the
  dive** or **Dived as #N** to open it in your log.
- **As planned** for a later dive of a series, in the planner, on the dive
  log's chart and in Compare, starts from what the dives before it were
  planned to leave, not from a fresh diver.
- **Link to a logged dive** joins a saved plan to a dive you have already
  logged, from the saved plans list or the plan's menu. The dive's
  [Compare](compare.md) section then shows the plan beside what you did, and the
  plan shows **Dived as #N**.

Your current plan stays as you left it while you move around the app.

---

## Gas Calculators

Calculators for the gas arithmetic divers do by hand or on a slate.

<!-- screenshot: images/planning/gas-calculators.png: gas calculators -->

| Calculator | What it does |
|------------|--------------|
| **MOD** | The maximum operating depth of a mix for a ppO₂ limit, in three modes: recreational nitrox, open-circuit technical (including the minimum depth for a hypoxic mix), and CCR. Remembers your last inputs. |
| **Best Mix** | The richest nitrox you can breathe at a target depth for a ppO₂ limit of 1.2, 1.4 or 1.6, with the MOD of common mixes for reference |
| **RMV** | Your breathing rate at the surface, from a logged dive or your own figures. See [Working out your RMV](#working-out-your-rmv). |
| **Consumption** | The gas a dive at an average depth and time uses at your RMV, and what that leaves in your cylinder |
| **Rock Bottom** | The minimum gas to get you and a buddy to the surface from depth, using stressed breathing rates, a problem-solving time, and an optional safety stop. Turn the dive before you reach it. |
| **MND/END** | The maximum narcotic depth of a mix for your END limit, and its equivalent narcotic depth at any depth |
| **ICD** | Whether a gas switch on ascent risks isobaric counterdiffusion, from how nitrogen and helium change between the two mixes |
| **Gas Density** | The density of a mix at depth, open circuit or CCR, against the recommended limits |

The END limit and whether oxygen counts as narcotic come from your settings.
Adding helium pushes the MND deeper, which is why trimix is used for deep diving.

### Working out your RMV

RMV (respiratory minute volume) is the gas you breathe per minute, converted to
surface pressure so that dives at different depths compare. Tap **Choose a dive**
to fill in the figures from your logbook, or enter the cylinder size, the start and
end pressure, the dive time and the average depth yourself:

RMV = gas used ÷ (dive time × ambient pressure at the average depth)

With a 12 L cylinder, 200 to 50 bar in 45 minutes at an average of 15 m, that is
1800 L ÷ (45 min × 2.5 bar) = 16 L/min. This is ideal gas; with the real gas model
in your settings the result is a few percent lower.

- A chosen dive gives the same RMV as its detail page. Time at the surface is left
  out of its time and average depth, and every cylinder you breathed counts.
- Minutes you logged on a cylinder as breathed at the surface count at surface
  pressure. They are shown below the time and depth, not added to them, so you can
  correct either one on its own.
- You can change any figure after choosing a dive.
- Figures you enter yourself count as air. With the real gas model that matters:
  for trimix or another gas, choose a logged dive, which brings its own mix.
- Rebreather dives have no RMV, because you breathe from the loop. Neither do
  dives fed from the surface or on an Avelo Hydrotank, where no pressure shows
  the gas you used.

**Plan gas use** takes the result to the Consumption calculator, rounded up to its
next step. In the dive planner, **Calculate RMV** under the bottom RMV opens the
same calculator, and **Use in plan** takes the result into the plan. Rock Bottom
asks for a stressed rate, so enter a higher figure there.

---

## Gas blender

Four calculators for filling cylinders.

> [!WARNING]
> Always analyze the finished mix before you dive it, and handle oxygen only
> with the training and the oxygen-clean equipment it requires.

| Calculator | What it does |
|------------|--------------|
| **Trimix blender** | The fill procedure for a trimix blend, with billing and a record of past fills |
| **Nitrox blender** | Enter pressure and oxygen content at the start and at the end. It shows how much oxygen and how much air to add, and the MOD of the result. When the cylinder already holds too much, it says how far to drain it. |
| **Top-up** | Which mix you get when you top up a part-filled cylinder with one gas, such as air on leftover trimix, and its MOD |
| **Transfill** | What both cylinders read, and which mix is in the receiving one, with its MOD, after gas flows over from a storage cylinder. Nitrox and trimix work in both. **Equalize** lets the pressures meet; **Raise pressure by** stops after a fixed increase. **Carry over storage pressure** sets up the next cylinder. |

In the last three, **Choose cylinder** takes the details from one of your own
cylinders (by list or by scanning its label) or from a tank preset. A cylinder
with a recorded fill also brings its last mix.

In Transfill, a diver who uses liters enters a cylinder's water volume. In cubic
feet, enter its rated capacity and the working pressure it is rated at, such as
80 cuft at 3000 psi.

The calculators point out a pressure above the cylinder's working pressure, a
mix that is not breathable at the surface, and gas rich enough in oxygen that
the cylinder must be oxygen clean. These notes never stop you from calculating.

All four use the gas model and the temperatures from **Settings > Manage >
Trimix Mixer**, so a change there reaches all of them; only Transfill leaves out
the fill temperature. The sliders icon at the top of a calculator opens the
settings that calculator uses. Transfill results are for cylinders that have settled at the
settled temperature: right after filling, the receiving cylinder is warm and
reads higher.

---

## Weight Calculator

The weight calculator predicts how much lead your rig needs and where to put it,
from your own weighting history, your gear and the physics of your cylinders. It has
its own page: see [Weight Planner](weight-planner.md).

---

## Trim Calculator

The trim calculator works out how your lead and gear balance you in the water:
level, head-heavy or feet-heavy, and whether you roll to one side. It opens on
your latest logged dive, and **Change dive** picks another; the dive needs its
cylinders or an exposure suit logged. You see the diver from the side and from
behind, with a **Pitch** and a **Roll** reading.

It is a try-out, and nothing is saved: drag a weight on either diver to move
it, change the arm and knee position or the cylinder's height on the band, or
add a test item. **Level me** lists what would level you, such as carrying less
lead, moving lead or sliding the cylinder, and **Apply** tries a fix out.

---

## Surface Interval

When you plan a second dive in a day, the surface-interval tool tells you how
long to wait. It models how your tissues off-gas at the surface and finds the
shortest surface interval that keeps the next dive within its no-decompression
limit.

Enter:

- **First Dive:** the depth (6 to 60 m), time (5 to 120 minutes) and gas of the
  dive you made.
- **Second Dive:** the depth, time and gas of the dive you plan.
- Your current surface interval, with the slider under the tissue chart (up to 4
  hours).

The tool shows the **Minimum Surface Interval**, whether your current interval
is already enough, and the **NDL for 2nd Dive** once you have waited. If no
wait of up to six hours makes the second dive a no-stop dive, it says so.

The **Tissue Recovery** chart plots all 16 compartments off-gassing, grouped into
fast, medium and slow tissues, with markers for now and for the minimum
interval.

> [!NOTE]
> This tool uses the Bühlmann ZH-L16C model with your gradient-factor settings.
> Its results are planning estimates and may differ from your dive computer,
> which is what you should follow between dives.

---

## Flying after diving

A countdown to when you can fly, from the DAN/UHMS guideline intervals for your
dives of the last 48 hours: 12, 18 or 24 hours after a single no-deco dive,
repetitive dives, or a deco dive (or 18, 24 or 48 hours with the Strict
setting). See [Safety](safety.md#flying-after-diving).

## Current CNS/OTU load

Your oxygen exposure right now. CNS decays with a 90-minute half-time and the
page updates every minute. OTU is shown for the run of consecutive diving days
your last dive belongs to, against the REPEX limit for that many days (850 for
one day, 1400 for two, 2660 for seven, 4500 for fifteen), and no single day may
go above 850. A whole calendar day without a dive ends the run. OTU itself is
counted minute by minute while ppO₂ is above 0.5 bar, each minute adding
((ppO₂ − 0.5) / 0.5)^0.83. Some dive computers are more conservative and warn at
300 OTU a day; Submersion follows the published REPEX tables (Hamilton, SPUMS
Journal 1997).

ESOT (equivalent surface oxygen time, from DMAC 35 Rev. 1) is shown under OTU:
the dose since your last 12-hour rest, recovering minute by minute, against the
cap for today in your run of diving days, and the run's diving days against
what its highest day allows. When everything has cleared, it reads "No active
load".

## Unit converter

The unit converter turns a value between metric and imperial units: depth,
pressure, temperature, weight, gas volume, altitude and distance. Two more
categories do the arithmetic that is easy to get wrong by hand. **Cylinder**
converts between a water volume and a rated capacity at a working pressure,
and names the cylinder the figures match, so an AL80 reads 77.4 cuft, its
rating. **SAC / RMV** converts a gas rate between pressure per minute and
volume per minute for the cylinder it was measured on.

---

Your entries in the gas calculators, the gas blender and the surface-interval
tool are kept while the app is open and reset when you restart it, with two
exceptions: the MOD calculator remembers its inputs, and the Trimix blender
keeps its fill gases, conditions and billing defaults (also in
**Settings > Manage > Trimix Mixer**). There, the order of the **Fill gases**
is the order the blender fills them in: drag a gas by its handle (≡) on the
right of its name to move it, together with its price and purge volume. With the
keyboard, Tab to the handle and press Alt+Up or Alt+Down. Tapping or clicking
the handle, or pressing Enter on it, opens a menu with **Move up** and **Move
down**, which also works with a screen reader. The
weight calculator starts fresh each time.
To keep a dive, save the plan or log it.

## See also

- [Logging Dives](dive-logging.md): record the dive you actually made
- [Dive Computers](dive-computer.md): download real profiles instead of planning by hand
- [Settings](settings.md): the gradient factors, ppO₂ limits and units these tools use
- [Glossary](glossary.md): MOD, END, MND, GF, ppO₂, RMV and the other terms used here
- [Safety](safety.md): flying after diving, the post-dive review, and the emergency card
- [Weight Planner](weight-planner.md): predicted lead and placement from your own weighting history
