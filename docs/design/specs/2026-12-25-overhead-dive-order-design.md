# Overhead planner: enter the dive in the order it is dived

Issue #6156. Builds on
[the overhead planner's design](2026-12-07-cave-overhead-planning-design.md)
(issue #5534) and replaces how its route is entered: D17, D21, D24 in part and
D26 there.

## Problem

A junction, a bend and "Back to" were markers after a segment, and each carried
the heading and current of the passage **after** it. The diver had to announce
what comes next, and the first passage's heading lived in another card.

## What the diver enters

The list has two kinds of rows, in the order the dive is swum:

- **Segment**: depth and time as before, and optionally a heading, a current and
  where it starts.
- **T reached**: only a name. A name used before means the team is back at that
  T by another passage, which closes a loop.

There is no bend: a change of direction is a segment with another heading.

**Starts at** is the last point, or a T already reached. The planner swims the
way back to that T and shows it as a grey row that cannot be edited.

**Current** is said from the diver's side, "against me" or "with me", for the
direction the segment is swum in. The planner turns it round on the ways back it
computes. It applies to every segment after it until it is changed; "No current"
is a value of its own. Values taken over are greyed.

After a T the water can differ. The suggestion there is the current with which
that T was *first* reached, so a main passage goes on with its current after a
still loop. While a plan has any current, the first segment after a T says
**Check the current** until the diver confirms or changes it, and the result
says how many are left. Nothing is blocked.

## Way back

Only through passages dived on this dive, and among those the one that needs the
least gas: seconds times ambient pressure, in the plan's water and at its
altitude. A current counts through the time it costs, and a passage it bars is
out. Five minutes at 40 m cost 500 L at 20 L/min, eight at 10 m cost 320 L: the
planner takes the second. A loop counts as closed once the same T is entered
again; until then the way back leads through all of it.

The last climb of an exit, all the legs at its end that only rise to the surface,
is flown no faster than the ascent rate, and the ways out are compared with it at
that rate. A passage dropped down in two minutes is no two-minute way up: by its
time on the way in, it could win against a direct climb that needs less gas. A
way back to a T has no such climb and keeps its times.

## Moving and deleting

- A row moves alone. A segment takes what was entered on it along; what it took
  over follows its new place.
- A segment that starts at a T stays after that T. A move that would change this
  is refused, with the reason.
- Deleting a segment leaves the T after it, reached that much earlier: where the
  deleted segment started, also when that was a T further back. With no segment
  left before it, the T is at the entrance. A T that only closed a loop goes with
  the passage that closed it, and the next segment starts at that T.
- Removing a waypoint in the chart gives the segment's time to the next one, and
  the two are one segment from where the first started. The way out must not come
  out too short for it: a new T between them is reached at the end of the merged
  segment, a T that closed a loop there goes, and of their two currents the one
  with the longer way back stays. A current the team cannot beat counts as the
  longest.
- Deleting a T asks first when segments start at it; they carry on from the last
  point then.
- Renaming a T renames its later rows and the segments that start at it.
  Renaming a row that only reused the name changes that row.

## Model

`RouteEntry` in `PlanOverhead.entry` holds the Ts (`RouteJunction`: id, the
segment it follows, name) and what each segment carries (`SegmentRoute`:
heading, or that it is not known, current against the team in m/min, start).
`compileRouteEntry` turns it into the markers `OverheadRoute.build` already
reads, so the calculator, the sketch, the schedule and the slate stay as they
are. `resolveRouteEntry` fills in what a segment takes over; the list, the editor
and the compiler share it.

## Storage and older plans

Still `dive_plans.overhead_json`, with no schema change. The entry is stored
under `route`. Beside it `markers` and `entrance` are written in the older form,
derived from the entry, so a device not updated yet plans the same swim in.
This build never reads them when there is a `route`.

The ways back can differ there. An older build retraces the last way to a T and
exits by the shortest time; this one takes the least gas for both. The older form
names only the T, not the way to it, so such a plan shows another run time and
gas need until the device is updated. The retraced way is one of those this build
chooses from, so it never needs less gas for the swim.

Nor can the older form name a T at the entrance: a marker there needs a segment
to follow, and one naming it reads as no marker. Left out, the older build would
skip the way back to that T and start the next segment at the wrong depth. So a
marker that comes back to such a T is written without a label. An older build
that knows overhead plans then sees that it cannot read the block whole, keeps
the stored ways back and exit as the diver's own segments, and drops the overhead
settings. It shows the dive as planned; if it saves the plan, the settings are
gone for the other devices too. A plan with a T at the entrance that nothing
comes back to is read as before.

A plan or plan file without `route` is migrated when it is read
(`withRouteEntry`):

| Stored before | Becomes |
| --- | --- |
| Heading of a passage, the entrance's included | Heading of each segment in it |
| Current "flows out" / "flows in" | "Against me" / "with me" on the first segment of the passage, the other way round on a passage swum towards the entrance |
| A passage without a current, on a plan that has one | "No current" |
| Junction | T reached |
| Bend | Nothing of its own: the segments after it have the new heading |
| Bend without a heading | "Not known" on the segment after it, so it does not take over the heading before the bend |
| "Back to T1" | "Starts at T1" on the segment after it |
| A junction after a "Back to" on the same segment | A new name: a T right after the one gone back to. A name known already: only the start of the segment after it |
| A last "Back to" with no segment after it | Dropped where the exit passes that T itself. Where it does not, as in a loop, a segment without time at that T, which "Starts at" it |

The result depends on the stored plan alone, so two devices agree. An older
build that saves the plan drops `route`; its markers are migrated again.

## Decisions

| # | Question | Chosen | Rejected | Why |
| --- | --- | --- | --- | --- |
| 1 | Storage | A new key in the same JSON, with the older form beside it | A schema change; replacing the markers | Older builds in a sync go on planning the dive, with their own way back, and no column is added. |
| 2 | Engine | Compile the entry into the existing markers | Rewrite the route builder | The builder and what reads it are well tested; only the input changes. |
| 3 | Which way back | Least gas | Shortest time (D17); the same way in | Gas is what runs out. At one depth both are the same. |
| 4 | Sign rule for older plans | Which passages led out is still decided by time | Decide it by gas | The stored sign was read that way; deciding anew would turn currents round in old plans. |
| 5 | Last "Back to" of an older plan | Dropped where the exit passes that T | A row for it in every plan | There is nothing after it to start, and the exit swims that way itself. The way in now ends at the end of the side passage, which is where the team turns. Where the exit would not pass that T, dropping it would leave out swimming the diver planned, so it stays on a segment without time. |
| 6 | "Confirm" on a suggested current | Writes the suggestion as the segment's own value | A separate "checked" flag | One value to store, and moving the segment keeps what the diver confirmed. |
| 7 | A segment that starts at a T not reached, as a file can hold | It carries on from the last point, and its row says so | Drop the start | The T can be named again later. |
| 8 | A change of current alone | No line in the schedule | A "bend" line | The team does not turn there. |
| 9 | A T at the entrance that the dive comes back to, on an older build | It keeps the stored dive and drops the overhead settings | A marker it ignores | A plan without its settings still shows the right depths and gas; one without the way back does not. |
| 10 | Profile notes | Unchanged | Move them into the list | They belong to a time, not to the route. |
