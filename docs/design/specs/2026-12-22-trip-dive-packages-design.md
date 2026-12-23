# Dive packages and courses on trip costs (issue #5959)

Release: v1.8.9. Builds on #5286 (centre prices, trip and dive costs) and
#5912 (course cost).

## Intent

A diver who buys "2-Tank Boat Dive x4" wants to say it holds 8 dives, use
those up as the dives are logged, see what each dive cost on the dive, and
see on the trip what was paid and how many dives are left. A course booked on
a trip should point at its course record.

Today there is no link between a package and its dives. A diver who wants a
cost on each dive types the share by hand, and the trip then counts the
package and the shares, so the money is counted twice.

## Goals

1. A dive package line on a trip says how many dives it covers.
2. The diver picks which logged dives used it. The line shows used and left.
3. A covered dive shows its share of the package as its cost.
4. Money for a covered dive counts once, everywhere it is totalled.
5. A course line can point at a course, whose page then shows that cost.

## Non-goals

- Assigning dives without the diver confirming them.
- Assigning a dive to a package from the dive page.
- Packages that span trips, or that no trip holds.
- Splitting boat fees, nitrox, rentals or course fees over dives.
- Counting course costs in Dive spending (settled in #5912).
- UDDF or CSV export of trip cost lines (none exists today).

## Anti-goals (a failure even if it technically works)

- A package and its dives' shares both added into one total.
- Shares that add up to more than the line's price.
- A typed cost deleted or overwritten because a dive joined a package.
- Assigning a dive to a package marking the dive itself as edited: a dive
  syncs as a whole row, so that could discard an edit made on another device.
- A Planned line changing what counts as spent.

## Approaches

1. **A link table between cost lines and dives (chosen).** One small record
   per covered dive, named after the dive, so a dive is on one package at
   most and two devices that disagree settle on one. Assigning never touches
   the dive's row, and links save with the trip's other edits. Cost: a new
   synced table with its registrations.
2. A "covered by" column on `dives`. No new table and the simplest read, but
   every assignment re-stamps the dive and can overwrite a newer edit from
   another device. Rejected.
3. A list of dive ids inside the cost line. Two devices editing one line lose
   assignments. Rejected.

## Decided with the maintainer

- Dives are picked by hand, with likely ones ticked in advance.
- Once a dive is on a package, the package sets its cost. A cost typed on the
  dive is kept but not counted, and counts again if the dive leaves the
  package.
- The link table (approach 1).

Everything below is the design's own call unless it restates one of these.

## Rules

**What covers dives.** Lines of kind Dive package cover `quantity` times
"dives in each"; lines of kind Single dive cover `quantity`. The result is
rounded down to whole dives. A package line with no count covers none and
behaves as it does today. Other kinds never cover dives.

**Which dives can be assigned.** The line's diver's own logged dives (not
planned, not drafts) on the line's trip or, when that trip is a parent, on
its side trips. A line on a side trip covers that side trip's dives.

**When an assignment counts.** Only while the dive is one that could be
assigned under the rule above and the line covers at least one dive. If the
dive is later moved to another trip, the assignment is ignored in every
figure, and works again if the dive comes back. Saving a line that no longer
covers any dive (another kind, a cleared count, a quantity that rounds down to
none) releases its dives, and the sheet says so first. This rule lives in one
shared SQL fragment, as `side_trip_sql.dart` does for side trips.

**A dive's share.** The line's total divided by the larger of dives covered
and dives assigned. Normally that is the dives covered, so the share does not
move as dives are added. If more dives are assigned than covered (the count
was lowered, or two devices each filled the package), the divisor grows and
the shares still never exceed the line's price.

**Paid and Planned.** Dives can be assigned to either. Only a Paid line sets
a dive's cost and sets its typed cost aside. While the line is Planned, the
typed cost counts as today.

**One package per dive.** Ticking a dive that is on another line moves it.

**Rounding.** Shares are rounded only for display. Totals use the line's
price, never a sum of shares.

## Screens

### Cost line sheet

```
What it was for   [ 2-Tank Boat Dive            ]
Type              [ Dive package              v ]
Dive center       [ Salty Endeavors           v ]
Quantity [ 4 ]  Price each [ 121.80 ]  [ USD v ]
Dives in each [ 2 ]
8 dives in all, $60.90 a dive
Dives                                          >
5 of 8 used, 3 left ($182.70)
```

- "Dives in each" shows for Dive package only: a whole number of 1 or more,
  or blank. A Single dive line shows the summary and the Dives row without
  the field.
- When a package line has no count and was made from a centre price that has
  one, the field offers that count as a one-tap fill, as the dive's Cost row
  offers a centre price. It is never filled in unasked, so a count the diver
  cleared stays cleared.
- The Dives row shows once the line covers at least one dive.
- Lines added by "Estimate from prices" carry the price's dive count.
- Course lines show an optional Course field listing the diver's courses and
  None. Picking one fills a blank "What it was for" with the course's name.
- Changing the type away from Course clears the course. Any change that leaves
  the line covering no dives, with dives assigned, says that they will be
  released.

### Choosing the dives

A sheet opened from the Dives row, listing the assignable dives oldest first:
number, site, date and centre, with a count of ticked dives against the
dives covered.

- The first time (no dives assigned yet), it ticks in advance the dives at
  the line's centre that have no typed cost and are on no other line, oldest
  first, up to the count. A line with no centre ticks none. Nothing is held
  until the diver confirms.
- Later openings tick what is assigned, and offer one action to tick the
  remaining dives at the centre under the same conditions.
- A dive with a typed cost says so and that it will not count while the dive
  is on the package. A dive on another line names that line.
- At the count, unticked dives cannot be ticked, and the sheet says all dives
  are used. An over-assigned line opens with its ticks intact and says how
  many to remove; it can still be confirmed.
- With no assignable dives, it says the trip has no logged dives yet.

Assignments are held with the trip's other edits and written at Save, in the
same transaction and History entry; Cancel discards them.

### Costs tab

- A covering line adds "5 of 8 dives used, 3 left". If dives at its centre
  could still be ticked, it adds "2 more dives at this center"; tapping the
  line opens it. An over-assigned line says "9 dives on a package of 8".
- A dive on a Paid line has no "own cost" row, and its typed cost is in no
  total.
- The totals area adds "3 package dives left" over all Paid lines, when any
  are left.
- On a side trip's own tab, a dive covered by a Paid line of the parent trip
  shows a read-only row naming that line and trip, with no amount, and is in
  no total there: the money is the parent's.
- Paid, Planned and per dive keep their meaning.

### Dive page

- View: Cost shows the share with "From 2-Tank Boat Dive" under it, and opens
  the trip when tapped. On a Planned line the row reads "Planned cost", beside
  the typed cost if there is one.
- Edit: the Cost row stays editable. On a Paid line it adds that the package
  sets this dive's cost and what is typed is not counted.
- The centre's single-dive price is not offered on a dive that is on any line,
  nor while a Paid package from that centre on the trip has no count or has
  dives left (the dive most likely belongs to it). Once every such package is
  used up, the price is offered, so a ninth dive after an 8-dive package gets
  it. This replaces today's rule, which stops offering it for the whole trip.

### Course page and list

- With Paid lines pointing at the course, Cost shows their sum per currency
  (a deposit and a balance add up) with the trip's name, opening the trip when
  tapped. A typed cost is kept and set aside, as on dives. Planned lines show
  as "Planned cost".
- The course table's Cost column shows the same figure as the page. For lines
  in several currencies it shows and sorts by the first by currency code.
- The course PDF stays without a price: it is the instructor-signed training
  log, and #5912 left cost off it on purpose.
- The Cost edit row says when trip lines set the cost.

### Insights

- Dive spending leaves out the typed cost of a dive on a Paid line.
- The site map puts each share on its own dive's site. What is left of the
  line (unused dives) spreads over the trip's logged dives, as all trip money
  does today, so the map and the spending report still agree. A line with no
  dives assigned behaves exactly as today.

## Data

- **`trip_costs.dives_each`** (int, nullable): dives in one of `quantity`,
  for packages. Same meaning as `dive_center_prices.dive_count`.
- **`trip_costs.course_id`** (text, nullable, references `courses`, set null
  on delete). Deleting a course clears it on its lines through the course
  repository, so the change syncs.
- **`trip_cost_dives`** (new): `id`, `trip_cost_id` (references `trip_costs`,
  cascade), `dive_id` (references `dives`, cascade), `created_at`, `hlc`. The
  id is a UUIDv5 of the dive id alone and must never change once shipped.
  Moving a dive rewrites its one row. The table is a child with its own sync
  clock, following `course_requirement_dives` and the #1769 rules: neither
  the dive nor the line is re-stamped for a link change.
- One migration rung, next free number at build time, nothing backfilled.
  Table in `lib/core/database/tables/`, rung in `migrations/`.

## Lifecycle

- Deleting a line, a trip or a diver removes their links with deletion
  records, as the lines themselves are. Deleting a dive removes its link.
- Combining or consolidating dives: the surviving dive keeps its own link,
  else takes the first one among the dives folded into it. A link that counts
  for the surviving dive goes before one kept from a trip it has left. Undo
  puts the links back, as it does course credits.
- Splitting a dive leaves the link on the original; new dives have none.

## Agent access and demo data

- Reading and writing a trip cost line covers dives in each, its course and
  its dives, under the same rules as the screens (own logged dives on the
  trip, one line per dive). A write that would leave more dives on the line
  than it covers is refused, whether it adds dives or lowers the count.
- `cost` on a dive or course stays the typed value; each document adds the
  line that sets its cost, when there is one.
- The demo log gains a package with assigned dives and a linked course.

## Range checks

- A trip with no logged dives, one, and 60; a package of 1 and of 50; two
  packages at one centre; a trip with side trips; a shared trip where each
  profile sees only its own.
- A diver with 15,000 dives opening Insights and any dive page: link reads
  use an index on `trip_cost_id` and the dive's derived id.
- Long line names and prices at phone and desktop widths; right-to-left.

## Left to the builder

- Widget and file split within the 800-line limit, and exact strings (all
  localised).
- Whether assignments are carried on the cost line entity or held beside it.
- Sync, change history, conflict label and guard registrations, following
  `trip_costs` and `course_requirement_dives`.
