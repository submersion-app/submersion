# Cylinders in gas order: design

Issue: #5806. Release: v1.8.9. Size: a small change, one shared ordering
function used by every screen that lists a dive's cylinders.

## Intent

A dive's cylinders are listed in stored order (`tank_order`), which is whatever
order the computer, the import or hand entry produced. On a CCR dive that puts
the diluent and the O2 supply below the bailouts, and the bailouts come in no
useful order. Divers think of cylinders by gas, so the lists should too.

**Goals**

- One order, by gas, wherever a dive's or a plan's cylinders are listed.
- "Cylinder 2" means the same bottle on every screen that shows a dive.

**Not in this change**

- Reordering by hand. There is no control for it today. If one is added later,
  a manual order wins over this one.
- Stored data. `tank_order` is not rewritten; there is no migration, nothing
  new to sync, and no setting.

**What would make it a failure**

- A calculation, re-import or gas switch that changes because a list moved.
- Rows that jump while the diver is typing in them.

## The order

1. Diluent.
2. O2 supply.
3. Every other breathed cylinder.
4. Suit inflation bottles. They are not breathed, and argon (0% O2) would
   otherwise come first.

Within each group: lowest O2 first, then highest helium, then stored order.

- O2 and helium are compared in whole percent, as gas names show them. A
  sidemount pair analysed at 32.1% and 31.8% is a tie, so left and right keep
  their stored order.
- The groups come from the cylinder's role, not the dive mode. Open circuit
  dives have no loop cylinders, so they start at group 3.

The CCR dive from the issue:

| Today | In gas order |
| --- | --- |
| O2 (bailout) | Tx 8/75 (diluent) |
| EAN50 (bailout) | O2 (O2 supply) |
| Tx 18/42 (bailout) | Tx 9/71 (bailout) |
| Tx 9/71 (bailout) | Tx 18/42 (bailout) |
| Tx 8/75 (diluent) | EAN50 (bailout) |
| O2 (O2 supply) | O2 (bailout) |

By O2 alone, a nitrox dive with an air pony lists the pony first. That is the
rule as the issue states it.

## Approaches

| Approach | Trade-off |
| --- | --- |
| **Sort where cylinders are listed (picked)** | Calculations and matching keep stored order. Each listing screen has to call the function. |
| Sort when a dive is loaded | One place to change, but 25 places read `tanks.first` as the main cylinder, and others match by position. Their results would change without anyone noticing. |
| Rewrite `tank_order` | Loses the computer's order, which re-import and re-parse rely on, and needs a migration and a sync repair. |

The maintainer chose automatic order only, without a manual reorder control.

## Where it applies

- **Dive page:** the Cylinders card, the profile legend and chart options, the
  gas switch editor's cylinder menu, and the pressure reassign sheet and picker.
- **Photo and video overlay:** the dive computer face's cylinder slots.
- **Planner:** the cylinder chips and the gas menus. Loop and bailout cylinders
  stay in their separate groups.
- **Dive Lab:** the cylinder menus.
- **Dive centers:** the cylinders of the last dive on the rental card.
- **Printed logbook:** the detailed PDF's cylinder list.

The planner's gas results and the printed slate are left alone. They are
already sorted by when each cylinder is first breathed (#3133), so each line can
be checked against the schedule above it.

UDDF and other data exports keep stored order, because the file has to read
back in as the same dive.

## Numbers

An unnamed cylinder can be called by its place, "Cylinder 2". The number follows
the gas order, so the top row is Cylinder 1. `CylinderNamer` sorts the list it
is given, so a screen cannot number cylinders differently by passing them in
another order.

Some places number cylinders on their own, and they follow the same order: data
quality messages (which looked the number up in SQL or stored it with the
finding), the re-import review of values set by hand, a trip's list of unlinked
cylinders, the 3D dive readout and the printed logbook. A finding stored before
this change shows the cylinder's current number, so nothing has to be scanned
again.

**Bulk edit is the exception.** "Roles by position" gives the first logged
cylinder the first role, which is how a sidemount pair logged under two gases is
told left from right. Following gas order there could swap the two, so it keeps
stored order. Its hint changes from "in cylinder order" to "in the order they
were logged".

## The cylinder editor

- Rows are in gas order when the editor opens and stay put until it closes, even
  if a mix or role changes. A row's number is its place in the editor, and the
  gas switches and dialogs opened from the editor use the same numbers.
- A cylinder added while editing goes at the bottom.
- After saving, the card shows the new gas order.
- Only the view is sorted. Saving never renumbers `tank_order` because of it.

## Left to the builder

- The function sits with the dive log's domain code, beside `DiveTank`, and
  returns a new list.
- Tests: the order itself (the CCR example, ties, suit bottle, impossible mixes),
  each listing screen, matching numbers between the card and data quality
  messages, and an editor test that rows hold still and saving leaves
  `tank_order` alone.
