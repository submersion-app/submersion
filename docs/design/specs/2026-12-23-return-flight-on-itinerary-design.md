# Return flight on the trip itinerary: design

Issue: #5837. Release: v1.8.9. Size: a small change to three widgets; no new
data, no migration, no new strings.

## Intent

A diver counting down to a flight home wants to enter its time on the
itinerary, and to see which flight "Time left to dive" counts to.

Today the countdown runs from `Trip.returnFlightAt`, set only under Return
Flight in the trip header editor. The itinerary never shows it, and while the
window is open the countdown card says "Surface by" without naming the
departure, so the gap between the two looks like an assumption the app made.

**Goals**

- Set, change and clear the return flight from the itinerary's day sheet.
- Show the departure on the itinerary day it falls on.
- Name the departure on the countdown card in every state.

**Not in this change**

- Flights on other days (mid-trip hops, the outbound flight). The no-fly rules,
  flight numbers and airports are also unchanged.

**What would make it a failure**

- A second flight time that can disagree with the one in the trip header.
- Moving the flight to another date without the diver choosing to.

## Approaches

- **A (picked): the itinerary edits the trip's existing return flight.** One
  value, shown in two places. Covers the flight home, which is the common case.
- **B: a flight on any travel or disembark day.** Also covers mid-trip hops, but
  needs a new synced column, a migration, and a rule for keeping the trip's
  return flight in step. Too much for the less common case; A does not block it.

## Behaviour

**Day sheet.** A Return Flight row, under the day type, with the same look and
the same clear button as the row in the trip header.

- It appears on one day only: the day the flight falls on, or the trip's last
  day when no flight is set or the flight falls on a date with no row. A day the
  itinerary kept from before the trip was shortened does not count as the last.
  The day type does not matter, because one and two day trips have no Travel day.
- Tapping it asks for a time only, starting from the stored time, or 12:00. A
  new flight leaves on the trip's last day, as in the header, even where the
  itinerary stops short of it. An existing one keeps its own date.
- It reads as a time when the flight is on that day, and as a date and time
  when it is not (a flight the day after the trip ends). The header remains the
  place to change the date.
- The sheet's Save holds it with the day's other edits, and the trip's Save
  writes both. Dismissing the sheet drops it. The header row shows the same
  held value at once.

**Itinerary card.** The day the flight falls on gains a line, "Flight departs
14:30", with a takeoff icon, under the place. It shows locked and unlocked.

**Countdown card.** While the window is open, a second line names the
departure: "Surface by Thu 14:30", then "Flight departs Fri 14:30". Two lines
rather than one, so long translations and phone widths fit. The closed and
conflict states already name it.

All times use the diver's 12h or 24h setting. Every string already exists in
all locales.

## Left to the builder

- A pure helper decides which day carries the row, so the rule is tested without
  a widget. File layout and widget names are open.
- Tests: the helper (flight on a day, off the itinerary, none, an empty
  itinerary), the sheet (set, change, clear, dismiss), the held value reaching
  the header field, the card line, and the open countdown card.
