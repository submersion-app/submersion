# Courses on trips

Date: 2026-12-22. Issue: #5913. Status: approved 2026-12-22.

## Intent

A diver often plans a trip around a course, or fits a course into a trip.
Today the two know nothing of each other. The diver should be able to put a
course on a trip while planning it, say which days it runs once they know,
and see it on those days of the itinerary. A course can run over more than
one trip, and a trip can hold more than one course.

The purpose is planning ahead. Looking back comes along for free: dives
already logged for a course on a trip connect the two by themselves.

## Goals

- Put a course on a trip before the trip has dates, before it has an
  itinerary, and before the course has days or dives.
- Choose the days a course runs, from the trip or from a single day.
- See the course on its days, in the Itinerary tab and on the day's page.
- Add or remove the link from the trip's page or the course's page.
- Show a course on a trip, and the trip on the course, when the course's
  dives were logged there, with nothing to link by hand.

## Non-goals

- A course's cost is not added to the trip's costs or to Dive spending.
- No times of day, and no planned dives made from a course's days.
- No course filter or column in the trip list, and no trip filter in the
  course list.
- No new edge in Connections.
- Not in UDDF or PDF exports.

## Approaches considered

- **A. The course is linked to the trip, and the link holds its days**
  (chosen). Works with no trip dates, no itinerary and no days. One new
  synced table.
- **B. Courses on itinerary days only.** The smallest change, but an undated
  trip, or one with no itinerary, could hold no course.
- **C. One table for the trip and one for the days.** The same on screen as
  A, for two synced tables. If the second table pointed at itinerary days, a
  trip with no itinerary could have no course days; if it held dates instead,
  it would only be A's list of days spread over rows.

## Decided with the maintainer

- Approach A.
- The link can be added and removed from both pages. Days are chosen on the
  trip's page, where the dates are.
- When the trip's dates change, a course's days keep their calendar dates, as
  itinerary days do. The course stays on the trip, and days the change leaves
  behind are no longer shown (the exact rule is under Which days show).

## Design

### Data

`trip_courses`: `id`, `trip_id` and `course_id` (both cascade), `days`,
`created_at`, `updated_at`, `hlc`, and a unique (`trip_id`, `course_id`) key.

`days` is nullable text: a JSON array of calendar dates such as
`["2027-03-15","2027-03-16"]`, sorted and without repeats. Null means no days
are chosen. Dates are written as text so that a day never shifts with the
time zone, and are not tied to itinerary rows.

It follows `trip_site_wishes` (v409): a full synced entity (`tripCourses`)
with its own clock, tracked by the change log under its trip, tombstoned when
its trip, course or diver is deleted. The change is additive, so the
compatibility floor does not move.

Unlike a wish, a link's id is made from its trip and its course, as the id of
a dive's course link is. Two devices that link the same pair while apart
write one row, and the copy changed last stands with its days; the days of the
other copy are not joined to it. An id of its own per device would leave the
copy that gave way in that device's log, where a new device could read it
after the link was removed and put the course back.

The same id can be removed, put back and removed again, so the change made
last decides between a removal and a link too, whether or not the link was
published, and without a conflict to resolve. A device keeps the newest
removal it has seen for the devices that read its log.

The schema version is the next one free of both main and the open PRs when
the branch is pushed. On 2026-12-22 main is at 462 and several open PRs claim
463, one of them #6043.

### The courses of a trip

A course is on a trip when it is linked, or when a dive that belongs to it is
logged on the trip or one of its side trips. This is worked out when read,
never stored. Its days are the days chosen for it together with the days of
those dives. A planned dive not yet dived does not count as logged.

An entry that comes only from dives says "From your dives" and has no remove
action, since the dives are what put it there. Removing the link of a course
that also has dives on the trip leaves such an entry. Choosing a further day
for it links it to the trip.

A larger trip also shows the courses linked to its side trips, as it counts
their dives. Those rows name the side trip and are changed there, not on the
larger trip. The course page lists the trip a course is linked to or has
dives on, never the larger trip around it, so one side trip is not listed
twice.

A trip can be shared between profiles, and a course belongs to one diver.
Every page shows only the active diver's courses, and saving never touches
another diver's links.

### Which days show

A course's day shows when it is one of the days the trip's own pages show:
its dates, and any day outside them that the trip story still covers because
of a dive or an itinerary day with content (`tripStoryDaySpan`). Day numbers
count from the same first day. A chosen course day never adds a day to the
trip. When every chosen day of a course has been left behind, its row says
"Its days are outside the trip's dates" instead of "No days chosen".

### Trip page: the Courses card

A Courses card on the Overview, before Notes, both while the trip is being
prepared and from its first day on. A row per course:

    Courses                                             (pencil)
    Advanced Open Water
    SSI · Days 2 to 4
    Enriched Air Nitrox
    SSI · No days chosen

- Rows are ordered by first day, then those without days, then by name.
- Days next to each other are shortened to a range: "Days 2 to 4, 6". Day
  numbers are the ones the itinerary shows.
- On an undated trip the day part is left out.
- A tap opens the course.
- With no courses the card is left out of the page and offered in the strip
  of cards to add while the page is unlocked, as Notes is.

Editing opens the existing course checklist to add courses, including its New
course action. Each row then shows the trip's days as day chips to turn on and off,
and a remove action. A day with the course's dives is on and cannot be turned
off. Changes are held until the page's Save, as everywhere on the page.
Chosen days that do not show are kept in the stored link untouched, so they
show again if the dates move back.

### Itinerary days

- The day card in the Itinerary tab and the day's page show a chip per course
  on that day.
- The day sheet has a Courses field, using the same checklist. Ticking a
  course puts it on the day, and on the trip if it was not there yet.
  Unticking takes it off the day only; it stays on the trip. A course there
  because of that day's dives is listed under the field as "From your dives"
  and is not in the ticked selection, so nothing offers to remove it. The
  shared checklist itself does not change.

### Course page: the Trips card

A Trips card before the training dives: each trip's name, its dates (or "Dates
not set") and the course's days on it. A tap opens the trip. Editing adds
trips through the existing trip picker and removes them; a trip added here
has no days chosen. With no trips the card is left out and offered in the
strip, as on the trip page.

A course being created has neither card nor strip entry, and nor does a new
trip: both appear once the record exists.

### Undated courses

Nothing here reads a course's own start date, so courses without dates
(#6043) work whichever change merges first.

### Agent access

`trip_courses` is a read entity under its trip and a write family: link a
course, set its days, unlink it, through the same save path as the pages.

### Range of use

- A 30-day trip: day chips wrap, and ranges keep the row to a line or two.
- An instructor with 50 or more courses: the checklist already scrolls, and
  long course names wrap.
- A trip with thousands of dives: the courses from dives are one query, not
  one per dive.

## Testing

- Pure functions: merging linked and dived courses, their days, the order,
  the range text, and reading and writing `days` (bad text reads as none).
- The repository: add, change days, remove with a tombstone, the duplicate
  guard, cascades, another diver's links left alone, side trips' dives.
- The migration, the sync round trip, and settling two copies of one pair.
- The agent read and write family.
- Widgets at phone and desktop width: both cards, the day card, the day's
  page and the day sheet; empty, one course, many courses, an undated trip, a
  course only from dives, and a trip whose dates moved.
- A save from each page, and ticking a new course on a day.

## Settled while writing

Not discussed with the maintainer beforehand; each is a proposal to check.

- The Courses and Trips cards stay off the page while empty, and are added
  from the strip, as Notes is.
- A day with the course's logged dives cannot be turned off.
- A larger trip shows its side trips' courses, read-only.
- A row says so when all its chosen days fall outside the trip.
- Agents can read and change the link, as they can the wish list.

## Left to the builder

- Layout details within the conventions in `docs/developer/ui-conventions.md`.
- File layout, provider names and the wording of new strings, in all
  supported languages.
