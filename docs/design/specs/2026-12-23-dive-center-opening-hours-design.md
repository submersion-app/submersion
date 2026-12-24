# Dive center opening hours

Source: issue #4667. Release v1.8.9. Builds on the dive site hours of #5073
([design](2026-11-27-dive-site-contact-and-hours-design.md)), whose value type
was written so that dive centers could adopt it.

## Intent

Many dive centers open at different times on different days (Mon, Wed and Fri
17:00 to 20:00, Sat 10:00 to 14:00, closed otherwise). A center has only
"Fill hours" today: one opening and one closing time for every day, read by
the trip fill forecast. A diver should be able to record a center's real week
and see at a glance whether it is open.

## Goals

- A center can hold opening hours: weekly schedules with optional seasons,
  several time ranges per day, a 24/7 state and a free-text note.
- The center page shows them in an Opening hours section, with an "open now"
  line in the center's own time zone.
- The hours survive sync, backup, UDDF round trips and agent access.

## Non-goals

- Hours per gas, or per-day fill hours. The reporter asked to leave these
  out; the note covers them.
- Public-holiday calendars and one-off closures.
- An open or closed label on center lists or the picker.
- Any change to Fill hours or the trip fill forecast.

## Anti-goals

- A center with no hours looks exactly as it does today.
- The dive site page must not change in look or behaviour.
- A center marked permanently closed never reads "Open now".

## Approaches

| Question | Chosen | Not chosen |
| --- | --- | --- |
| Storage | One nullable JSON text column, as `dive_sites` has. It syncs and resolves as one value. | A table with a row per day: its own clocks, ordering and merge rules for data always read as one block. |
| Fill hours | Separate and unchanged (maintainer's choice). | Falling back to the day's opening hours when Fill hours are blank: a shop often stops filling before it closes, so the forecast's deadline could be too late. |
| Widgets | Move the site's hours editor and week view to `lib/shared/widgets/opening_hours/`; both pages use them. | A second copy for centers, or centers importing from the sites feature. |

## Design

- **Data.** Schema v530 adds `dive_centers.opening_hours` (text, nullable, no
  backfill, sync floor unchanged), re-asserted in `beforeOpen`. Open work
  claims 466 to 473. `DiveCenter.openingHours` is an `OpeningHours?`; empty
  hours are stored as null.
- **Page.** An Opening hours section directly after Contact, in the center
  page's own style (a title and a divider, no card). Hidden while empty;
  offered in the strip of cards to add while the page is unlocked.
- **Open now.** Worked out on the center's own clock when it has coordinates,
  else on the device's. A permanently closed center shows its week and note
  with no status line, and no day in bold.
- **Editing.** The site editor as it is, with the same checks: ranges that
  overlap, or that close before they open, block saving; hours already stored
  that would fail do not.
- **History and conflicts.** The card has its own id (`openingHours`), so
  History names it. Sync conflicts already know the `openingHours` field from
  sites and show it as a summary, chosen as a whole.
- **UDDF.** An `openinghours` element inside Submersion's own `center`
  element, holding the stored JSON, as for sites. The permanently closed
  mark goes with it, so a restored center that has shut never reads "Open
  now", and so do the fill hours, which UDDF did not carry before.
- **Agent access.** Center documents include `opening_hours`; center writes
  accept it with the validation site writes use, moved to a shared place.
- **Table editor.** Hours are not a column, and editing another column keeps
  them.

## Build order

1. Move the hours widgets and validation to shared code; sites use them.
2. Column, rung, backstop, entity, repository.
3. UDDF, agent access, conflict and table editor coverage.
4. Center section, editor and card registration.
5. Docs and screenshots.
