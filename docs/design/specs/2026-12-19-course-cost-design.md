# Course cost (issue #5912)

## Intent

A diver can record what a training course cost them, the same way a dive
records its own cost and a piece of gear its purchase price. The request
(issue #5912) asks for cost on courses "just like dives or equipment".

## Goals

- Store one amount and its currency on a course.
- Edit both on the course's Details card; show the amount there and in the
  course table.
- Carry the values through sync, UDDF export and import, the course PDF and
  agent access.

## Non-goals

- Counting course costs in Insights > Dive spending. Decided: record and show
  only. Trip cost lines already have a `course` kind, so counting both would
  count a course paid on a trip twice.
- Line items per course (tuition, materials, card fee).
- A price-list suggestion: a course's location is free text, not a dive
  centre, so there is no price list to read.
- Filtering courses by cost in the query language.

## Approaches

1. **Two columns on `courses`, as on `dives` (chosen).** `cost` REAL and
   `cost_currency` TEXT, both nullable. Matches the dive pattern and the
   issue's wording; the smallest change.
2. Line items in a new `course_costs` table. More than asked, and unlike
   dives.
3. A `trip_costs` line tied to the course. Leaves out courses taken at home
   and reopens double counting.

## Design

- **Data.** `courses.cost` (REAL, null when not recorded) and
  `courses.cost_currency` (TEXT, ISO 4217; null means the diver's default
  currency, as `dives.cost_currency`). A new migration rung adds both; the
  table's doc comments describe them (regenerate the SQL column notes). Both
  sync as course columns and appear in the sync conflict catalogue.
- **Entity.** `Course` gains `cost` and `costCurrency`, through `copyWith`,
  the repository mapping and the edit fields' `_with` builder (a cleared cost
  becomes null).
- **Edit.** The Details card gets a Cost row (`RecordNumberRow`, two decimals,
  no negatives, the currency as suffix) and a Currency row (the existing
  currency picker), below Location, as on the dive's Details card.
- **View.** The Details card shows "Cost: <formatted money>" when a cost is
  set, nothing otherwise. The course table gains a Cost column
  (`CourseField.cost`).
- **Elsewhere.** UDDF course export and import, the course PDF, and the agent
  access course document and writes carry the two values.

## Left to the builder

The exact UDDF element names, the label strings and the table column's sort
behaviour follow the existing dive cost and course patterns.
