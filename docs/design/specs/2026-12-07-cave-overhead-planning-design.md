# Cave and overhead planning on open circuit

Issue #5534. Stage 2 of Discussion #2294, refs #2164.

> Issue #6156 changed how the route is entered and which way out the planner
> takes: see
> [Overhead planner: enter the dive in the order it is dived](2026-12-25-overhead-dive-order-design.md).
> It replaces D17 (now the least gas, not the least time), D21 and D26; the
> chart is read-only (D24) once a segment starts at an earlier T.

## Goal

A team plans a cave or overhead dive on open circuit with the method it
already knows. The planner works that method through and shows every number
it uses. It never recommends a rule or a fraction. Guiding line from the
discussion: a transparent calculator for a method the diver already knows,
not a source of advice to trust blindly.

Nothing described here appears unless the diver switches the plan to
**Overhead**. A plan without the switch looks and computes exactly as before.

## Scope

One issue, one branch, one pull request, built in three phases with their
own commits:

- **Phase A:** overhead switch, team, team turn pressure, worst-case check,
  exit appended to the profile, assumptions sheet, slate table.
- **Phase B:** junctions on the way in, exit through dived passages only,
  route sketch with optional compass headings.
- **Phase C:** current per passage, team pace, the current-adjusted rule.

Out of scope: CCR/SCR in an overhead (stage 3), dropping and picking up
stages, traverses and circuits used as an exit unless dived on this dive,
agency presets, lines and navigation, real-gas compressibility (the planner
stays ideal-gas, and the sheet says so), light redundancy.

## Model

### Overhead settings (`PlanOverhead`)

Stored as JSON in a new nullable column `dive_plans.overhead_json` (schema
v446), the same way `annotations_json` stores plan notes (#3533). Older
builds ignore the column. `null` or `enabled: false` means no overhead.

```text
PlanOverhead
  enabled: bool
  team: List<OverheadBuddy>        // divers besides the active one
  markers: List<RouteMarker>       // Phase B
  currents: List<PassageCurrent>   // Phase C
  teamPaceMetersPerMinute: double? // Phase C, default 15
OverheadBuddy
  id, name, sacLitersPerMinute, cylinderLiters, startBar, reserveBar
```

The active diver is not stored in `team`. They are the plan itself: the
plan's back-gas cylinders (summed), the plan's SAC and each cylinder's
reserve. Doubles and sidemount are one cylinder with the total volume, as
today: the planner derives the cylinder roles itself, and on open circuit
only the cylinder the deepest leg breathes is back gas, so a second
cylinder of the same gas reads as a stage. No cylinder role is added for
either.

The rule is the plan's turn rule from Contingencies (all usable, halves,
thirds, quarters, sixths, custom). There is no second rule.

### The way in and the exit

The way in is the diver's own segments, as today. In Phase A they form one
straight passage from the entrance. The planner appends the exit to the
profile before it computes ascent and deco, so profile, runtime, deco and
gas describe the whole dive.

The appended exit segments are a cache, regenerated from the way in on every
change and saved in `plan.segments`, so older builds still show the whole
dive. They carry an id prefix `overhead-exit-` and are never treated as
segments the diver entered: the editor hides them, the engine strips and
regenerates them, a plan file import strips them.

### Junctions (Phase B)

A **route marker** sits between two segments of the way in and names the
place the team has reached:

- **Junction:** "at T1". A new name creates a node. Choosing a name already
  used ("back at T1 by another passage") joins the passage to that node.
- **Turn back to:** "back to T1 the same way". The planner mirrors the
  segments since T1 into the way in, as the team swims that side passage
  back out. The diver does not enter them twice.

The entrance is the implicit first node. Every run of segments between two
consecutive markers (or the entrance and the first marker) is a passage
between two nodes. The passages form a graph that contains **only passages
dived on this dive**, by construction. A passage that was never dived
cannot be an exit, because it is not in the graph (decision D17).

**Exit:** the shortest way, by time, from the team's position back to the
entrance through that graph. In a straight dive it is the way in mirrored.
After side passages it runs straight through the main passage. A circuit is
used as an exit only when the team has dived all of it on this dive.

### Route sketch (Phase B)

A plan-view drawing of the graph: entrance, junctions, passages, way in
(green), exit (red), turn point. Each passage may carry an optional compass
heading in degrees. With headings the sketch is laid out by heading and
length; without them it is schematic (the first passage straight down,
side passages at right angles, alternating sides). A passage's length is
its time times the team pace, so without current it is a relative length.
The sketch is shown in the planner and printed on the slate.

### Current (Phase C)

Each passage may carry a current in metres per minute, flowing towards the
entrance (positive, against the team on the way in) or away from it. With
team pace `v` (the slowest diver's swim speed) and current `c`:

- speed over ground in: `v − c`; the distance follows from the entered time:
  `d = t_in × (v − c)`
- speed over ground out: `v + c`; exit time `t_out = d / (v + c)`
- `v ≤ c` in either direction: the team cannot make way, a red warning, and
  the passage is not computed.

So the diver enters time and depth as before, and only the current and the
pace are new.

## Calculation

Per diver i, with V the cylinder volume in litres, P pressure in bar, SAC in
L/min at the surface, `p(d)` ambient pressure in bar at depth d. Ideal gas:
litres = V × bar.

1. **Floor:** `P_floor,i` = the diver's reserve. The minimum gas for a direct
   ascent is not used in an overhead: there is no direct ascent (D5).
2. **Usable gas:** `U_i = V_i × (P_start,i − P_floor,i)`.
3. **Share for the way in:** `A_i = f' × U_i`, where f is the rule's
   fraction and `f' = f / k` (D16) with k from Phase C, otherwise `f' = f`.
4. **Turn pressure by rule:** `P_rule,i = P_start,i − A_i / V_i`. This is
   the number each diver reads on their gauge.
5. **Use on the way in:** `C_i(t) = Σ SAC_i × p(d) × Δt` over the way in.
6. **Team turn:** `t_turn = min_i { t | C_i(t) = A_i }`: the first diver to
   use their share turns the team. If no one does, `t_turn` is the end of
   the way in.
7. **Pressure at the turn:** `P_turn,i = P_start,i − C_i(t_turn) / V_i`.
8. **Worst-case exit gas:** `E_k(t)` = gas diver k needs from point t to the
   entrance: the plan's problem-solving time at depth `d(t)`, then the exit
   from t (graph, current), both at `SAC_k × stress factor`. The stress factor
   is the plan's stressed SAC divided by its working SAC (Gas options), and
   the problem-solving time is the plan's value from the same place, so the
   minimum-gas sums and this check share one source. A factor of 1 and no
   problem-solving time give the plain rule's assumption.
9. **Worst-case check (red):** for every donor i and receiver j ≠ i, at every
   point t of the way in up to `t_turn`:
   `V_i × (P_i(t) − P_floor,i) ≥ E_i(t) + E_j(t)`. The planner reports the
   pair and the point with the largest shortfall, in litres: "Diver A has
   1,200 L at the turn and needs 1,800 L for themselves and Diver B."
   Checking every point matters once side passages exist: the end of a side
   passage can be further from the entrance than the turn point.
10. **Solo:** without buddies, `V_i × (P_i(t) − P_floor,i) ≥ E_i(t)`.
11. **Plan past the turn:** if the way in is longer than `t_turn`, red:
    "The plan goes past the turn point (42 of 35 min)."
12. **Ascent and deco** after the exit are computed by the engine as today and
    shown separately, not as part of the rule. If the donor's gas left after
    the worst-case exit does not cover them, a yellow note.
13. **What it never does:** suggest a fraction, show a limiting fraction, or
    change the plan (D7). Current changes the fraction by the fixed formula
    of D16 only.

In the plan's gas row the back-gas cylinder shows the team turn pressure
instead of the single-diver value, so there is one number, not two (D12).

## User interface

- **Setup:** an "Overhead" switch, offered for open circuit without a DPV
  mission (D13, D14). Its info button explains what it adds.
- **Team** section (overhead only): the active diver as the first row, read
  from the plan; buddies with name, SAC, cylinder, start and reserve. Add,
  edit, remove. No buddies is a solo plan.
- **Segments** (overhead only): between segments a marker can be inserted:
  junction or turn back to a junction. Phase C adds the passage current and
  team pace.
- **Overhead result** card: per diver the turn pressure by rule, the expected
  pressure at the turn, the worst-case need, and a status; the turn time;
  links to the sheet.
- **Assumptions & formulas** sheet: every input, intermediate value and
  formula, the stress factor and problem-solving time used, k and f' when
  current applies, and the limits (ideal gas, no stages, same pace when
  sharing).
- **Route sketch** (Phase B).
- **Slate:** a Team table (name, start, turn by rule, worst-case need), the
  route sketch, the assumptions line and a disclaimer.
- Warnings and the status chip carry the red checks.

Units follow the active diver's settings everywhere.

## Decisions

| # | Question | Decision | Rejected | Why |
|---|---|---|---|---|
| D1 | Reuse the DPV mission? | Reuse its pure building blocks where they fit; not its tables | Overhead as a mission mode | Mission tables carry required scooter columns (D2). |
| D2 | Where do team and route live? | JSON column `overhead_json` on `dive_plans` (v446) | Team rows in `dive_plan_mission_members` without a mission row | An older build saving a plan without a mission calls `deleteAll` on team rows, and that deletion syncs. A JSON column is ignored by older builds. |
| D4 | Cylinders per diver | Active diver: the plan's back-gas cylinders, summed. Buddies: one cylinder | A full cylinder list per buddy | No double entry of the diver's own cylinders. |
| D5 | Floor of usable gas | The diver's reserve | `max(reserve, minimum gas)` | No direct ascent in an overhead. |
| D6 | Who turns the team? | The first diver to use their share | A computed abort point as in the DPV mission | This is how cave teams dive. |
| D7 | Adjust the rule automatically? | No. Report only, show no limiting fraction anywhere | Pick a "safe" fraction; show the limiting fraction on the sheet | Not an advisor. Confirmed by the diver (F3). |
| D9 | Stress in the mandatory check? | Yes: one red check at `SAC × stress factor` plus problem-solving time; a factor of 1 plans without stress | A normal-SAC check plus a yellow stress check | The worst case is with stress; the diver controls it through the factor (F2). |
| D10 | Ascent and deco | Shown separately, yellow note when not covered | Part of the check | The rule covers the overhead part. Deco gases are their own cylinders (F6). |
| D11 | Which rule? | The plan's turn rule, quarters and sixths included | A rule of its own | One setting, one meaning. |
| D12 | Two turn pressures for one cylinder? | The team value replaces the single value | Show both | Two answers to one question are dangerous. |
| D13 | Rebreathers | Open circuit only | CCR now | Stage 3 covers CCR. |
| D14 | DPV mission and overhead together? | Mutually exclusive | Combine | Two teams in one plan would confuse. |
| D15 | Doubles and sidemount | Rule on the summed back gas; no new role | Per-cylinder rule; a sidemount role | The gas planner knows no doubles and should stay that way (F1). |
| D16 | Current | Adjust the fraction: `k = t_out(current) / t_out(no current)` over the exit from the end of the way in, `f' = f / k`; `k < 1` keeps `f`. Sheet shows k, f, f'; slate marks the turn as adjusted | `f' = 2f / (1 + k)`; time only, no adjustment | `f / k` keeps the rule's logic (reserve = partner's exit gas): with thirds and k = 1.5 the donor has 78 % and needs 2 × 33 %. With `2f / (1 + k)` the donor has 73 % and needs 2 × 40 %, and the slate value would fail the planner's own check (F4). k isolates the effect of current, so a shorter exit after side passages does not count as current. |
| D17 | Exit route | Shortest way by time through passages dived on this dive | Mirrored way in; shortest way through any known passage | Common practice is to exit the way you came; a passage not dived is no emergency exit. Markers build the graph, so only dived passages exist in it. |
| D18 | Route sketch | Drawn from the graph; optional headings; schematic without | Depth profile only; headings required | The diver wants a guide to follow. |
| D19 | Sharing pace | Same as the way in; the stress factor covers slower sharing | A time surcharge | Confirmed by the diver (F5). |
| D20 | Pace with current | One team pace (the slowest diver's), default 15 m/min | A pace per buddy | Only the slowest diver's pace matters; one field is simpler. |
| D21 | How junctions are entered | Markers between the diver's segments ("at T1", "back to T1 the same way") | A separate route editor with nodes and edges | The diver keeps entering time and depth in the segment list they know; a separate editor would duplicate it. |
| D22 | Where to check | Every point of the way in up to the turn | Only at the turn point | With side passages the worst point can be before the turn. |
| D23 | Generated segment ids | `overhead-<plan id>-...`, regenerated by the engine before every computation and by copies, contingencies and agent writes | A plain `overhead-` prefix; a flag column | Segment ids are unique across plans and the store renames a taken one, which would turn a second plan's exit into the diver's own segments. The id needs no schema change. |
| D24 | Chart editing with side-passage returns | The chart is read-only once a plan has a turn-back marker; waypoints are edited in the segment list | Map every chart edit through the route | The returns put time in the profile the segments do not hold, so handles and taps would land on the wrong segment. The segment list stays the editor (D21). |
| D25 | The exit's final climb to the entrance | The exit follows the passage up as it was swum in, never faster than the ascent rate; when the ascent owes a stop, the climb ends at the deepest stop and the engine flies the rest. A first engine pass without the climb finds that stop | Drop the whole climb and let the engine ascend from its foot | A passage sloping up to the entrance is swum, not ascended: dropping it cut minutes and gas from the exit. Ending at the first stop keeps every stop the engine needs. |
| D26 | A change of direction without a junction | A third marker kind, **Bend**: no name, its own heading and current for the passage after it. The route closes the passage at a hidden node that no other passage reaches, so the exit runs straight through it and the sketch draws a corner with no label | Require a junction for every heading change | Passages bend far more often than they branch; a junction name for every bend cluttered the list and the sketch, and offered a branch the exit could never take. |
| D27 | One moment across the views (#5540) | A shared hovered run-time range: a segment, a schedule line or a sketch passage sets it, the chart pointer keeps its own time, and every view lights what overlaps; the chart shades the range, the sketch lights each passage on the way in and on the exit | Link only the chart and the segment list | Comparing the sketch, the schedule and the profile is how a diver checks where in the cave each stop and minute falls; a mouse only, a phone stays as it is. |

## Risks

- **False confidence:** the sheet shows every formula, the slate carries a
  disclaimer, the planner gives no recommendations, and the checks are red.
- **Complexity:** without the switch nobody sees anything new.
- **Segment cache:** generated exit segments must never pass for the
  diver's own (prefix, stripped on every compute and on import), covered by
  tests.
- **Sync of the JSON column:** same position as `annotations_json`.
