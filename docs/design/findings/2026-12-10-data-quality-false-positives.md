# Data quality false positives in a real library (issues #5607 to #5611, #4574)

A real logbook of around a thousand dives, scanned by every detector, left
dozens of open findings. Each one was traced back to the stored rows to sort
real data errors from detector mistakes. This note records what was found and
the decisions taken in the fix.

## Method

The library was copied and scanned headless with the current detectors, then
again after each fix, and every remaining finding was read against its dive's
tanks, gas switches, pressure series and data sources. The redundant-source
cleanup was run on the copy against every file source, then undone, and the
source count and serials compared before and after.

## What the findings were

| Detector | Cause | Real error? |
| --- | --- | --- |
| `gas_mod` | Start gas taken as the first cylinder by order, not by role | No (#5607) |
| `tank_assignment` | CCR dives whose diluent series was copied onto the oxygen cylinder, reported as a duplicate cylinder | Yes, but misnamed (#5608) |
| `pressure_anomaly` | Rises at a shut valve, after surfacing, or from a stale first reading; dropouts as warnings | Mostly no (#5609) |
| `pressure_anomaly` | Series of several sources mixed on one cylinder | Yes |
| `source_conflict` | Logbook runtimes against partial recordings, identical copies, fragments without a duration | No (#5610) |
| `source_conflict` | Old UDDF exports that stored the bottom time as the dive time | Yes (#4181, #4574) |
| `missing_gas_switch` | A start on a leaner cylinder read as a mid-dive switch, switches between cylinders on one gas, switches placed at the surface | Mostly no (#5611) |

## Decisions

**Start gas.** `gas_mod` and the idle-cylinder check use `startingTankOf`, the
rule the dive's own timeline uses, instead of the first cylinder by order.
Rejected: a new heuristic of their own, which would disagree with the timeline.

**Copied series.** Two near-identical series on one computer's cylinders of
different gases (beyond half a percentage point) with no shared transmitter
are a copied series, not a duplicate cylinder. Tanks of two computers stay a
duplicate cylinder whatever their gases: two computers paired to one
transmitter each log the cylinder on the gas they were set to. The repair removes the copy from the cylinder
it does not belong to, chosen by which cylinder's recorded start and end
pressures lie closer to the series, compared on the endpoints both record.
When neither is closer by 10 bar, both removals are offered. Removing the
cylinder or swapping series is not offered: both cylinders are real.

**Copied series without a separate detector (#5609, point 5).** On the library,
the copied series were all reported by `tank_assignment` (copied series) or
`pressure_anomaly` (mixed sources, rises from another cylinder's data). A
separate detector would report them twice, so none was added.

**Benign rises.** A rise is not an anomaly when it starts below 15 bar (a shut
valve reopened), after surfacing, or at the series' first reading for at most
60 s. Dropouts stay reported, as info.

**Partial recordings.** A source inside the primary's window is judged on depth
within that window, not on its length, but only when it is a recording: a
download, or a source with samples of its own. A file source with neither is
still judged on its length, so an old export's bottom time is reported.
Rejected: exempting every source inside the window, which hid exactly the
#4574 case.

**Missing gas switch.** A leaner cylinder breathed from the start counts as the
start gas even when a richer stage carries the back gas role. A switch that
would fall at the surface moves to the next sample in the water; of several
regulators tried at the surface, the last one is suggested. A finding whose
switches are all between cylinders on one gas is info. The switch at the first
sample for a cylinder on the same gas is kept, because the per-cylinder
consumption (#4335) needs it.

A start whose first pressure fall is no faster than gas cooling in cold water
stays ambiguous: the detector reads it as cooling and may then suggest a
switch onto that cylinder later in the dive.

**Redundant file sources (#4574).** The cleanup removes a file source only when
the dive keeps a download of the same model (a vendor prefix may differ) with a
profile of its own, the serials do not contradict each other, and the removal
would take no profile, tank, pressure series, event or gas switch with it, by
the same ownership rules the removal deletes by. Each source is judged again
inside the removal's transaction. All removals run under one change log
operation, so one Undo restores them. On the library copy, around one in ten
file sources qualified, and Undo restored every source and serial.

**Conflicting sources card.** Each value names its source. When the source's
duration is under half the primary's, the card leads with removing it and puts
making it primary last; the Make primary dialog states the value the dive takes
on.
