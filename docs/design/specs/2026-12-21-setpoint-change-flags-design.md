# Planner: setpoint changes shown like gas switches (#6017)

## Intent

On a CCR plan the setpoint changes during the dive: at the switch depth on
the way down and on the way up, and where a leg sets its own setpoint. The
planner flags a gas switch on the chart, highlights it in the runtime table
and names it in the segment list, but showed a setpoint change nowhere. A
diver checking the plan against the dive they will fly had to work the
changes out from the ppO2 column.

## Goals and non-goals

- Show each setpoint change where the planner shows a gas switch, in the same
  visual language: chart flag, runtime table line, segment list.
- The switch by depth, down and up, counts, and so does a leg's own setpoint.
- Not here: a continuous setpoint line on the chart (#3716); open-circuit
  bailout, which has no setpoint and shows none; the ascent setpoint stages of
  #5923, which plug into the same mechanism once both are merged (each stage
  depth is one more cut depth).

## Approaches

1. **Changes computed once in the engine, read by every view** (chosen). The
   engine walks the authored legs and the computed ascent and records each
   change with its run time, depth and new setpoint
   (`PlanOutcome.setpointChanges`). The chart draws them, the runtime table
   maps them to the line whose run time they fall in, and the segment list
   runs the same walk over its own legs. One source, so the views agree.
2. **A setpoint per schedule row**, with changes read off row to row. Simple
   for the table, but a row's setpoint is read at one depth: the descent from
   the surface would never show its switch from low to high, and the chart
   would still need the crossing time.
3. **Each view works it out on its own.** Three copies of the same logic,
   free to drift apart.

## Behaviour

- **Where a change is.** A piece of the dive (an authored leg, a computed
  travel or stop) changes setpoint where it starts on a different setpoint
  from the one before, or where it crosses the switch depth. The setpoint is
  read between cuts, never on one, so the boundary rule of the switch
  (deeper than the switch depth is high) decides. The setpoint the dive
  starts on is not a change. A stretch off the loop has no setpoint and does
  not end the one in force, so coming back on another setpoint is a change.
  A change on an authored leg names that leg. The table and the segment list
  go by it rather than by run time, since a leg of zero minutes shares its
  moment with the next one.
- **Diluent switch stop.** The stop inserted for the gas switch time holds
  the setpoint of the segment it leads into, so two legs on one setpoint of
  their own keep it through the stop. That setpoint also loads the tissues.
- **Chart.** A flag like a gas flag: a dashed stem from the surface to the
  change and a pill reading "SP 1.3". Gas and setpoint flags are laid out
  together in time order (`gasFlagPills`), so neither prints over the other,
  and stop tags keep clear of both. On the way up between stops the flag
  sits where the line crosses the switch depth. A previewed contingency
  flags its own changes, as with its gas switches; the bailout picture has
  none.
- **Runtime table.** The ppO2 of the line a change falls in is highlighted in
  the gas switch colour, as the gas of a switch line is. Where the ppO2
  column already shows the new setpoint, no label is added. A computed
  ascent line reads its ppO2 at its deeper end, before a change on the way
  up, so it adds the label under its ppO2: "1.30", then "SP 0.7". The mark
  stays on that line rather than moving to the next, which a no-stop ascent
  does not have and which an authored ascent, read at its end, does not
  need.
  An authored leg that ends exactly on the switch depth reads the setpoint
  it was flown on, so an ascent to a stop at the switch depth reads the high
  one and the stop carries the mark. The bailout table's loop lines read the
  same way.
- **Segment list.** A leg on which the setpoint changes adds "Setpoint change
  to 1.3 bar" to its subtitle, as a gas switch adds "Gas switch to EAN50".
  A leg with two changes, such as a descent leaving an override for the low
  setpoint and then crossing the switch, names both in order. A change on a
  diluent switch stop, which has no row of its own, is named on the segment
  the stop leads into.
- **Format.** A setpoint prints to the tenth, or to the hundredth when it is
  set that finely. It is in bar and needs no unit conversion.

## Left to the builder

The flag colour: setpoint flags share the gas flag's colour and differ by
their text, so the two read as one family and status is never colour alone.
