# Trip Overview: one card under a cover photo

## Intent

On a trip's Overview, a trip with a cover photo shows the photo as a band
on its own, with the trip type, location and resort line and the four
totals (dives, runtime, max depth, sites) loose on the page below it. The
dive page's header puts its cover band and its stats in one card, which
reads as one block about the dive. The trip Overview should read the same
way: the photo and what is said about the trip under it belong together.

## Goals

- When the trip has a cover, the band, the type/location/resort line and
  the totals sit in one `Card`, the band across its top edge as on the
  dive header.
- The trip's name stays on the photo, as it is today.
- The same card on both pages that show the header line: the story's
  Trip page (in progress and past trips) and the Prepare overview
  (planned trips, which have no totals, so their card holds the band and
  the line).

## Non-goals

- A trip with no cover: unchanged. The line and the totals stay on the
  page, with no card.
- The dates line (and "Day N of M" for a trip under way) stays above, on
  the page.
- No text drawn over the photo beyond the name it already shows.
- The header editor (Choose and Remove cover, type, location and so on)
  is unchanged.

## Anti-goals

- The card must not shift when the cover loads or fails to draw:
  `CoverBand` already keeps its height with a placeholder.
- No new card for a trip whose header has nothing to show.

## Approaches

| | What | Trade-off |
| --- | --- | --- |
| A (chosen) | One card: band on top, line and totals inside the card | Closest to the dive header; every value on a plain surface, readable on any photo |
| B | Everything over a taller photo with a deeper scrim | Most striking, but small labels lose contrast on bright photos and crowd a phone width |
| C | Name, dates and line on the photo, totals in the card | Middle ground; still puts small text on the photo |

Eric picked A.

## Design

- `TripHeaderRows` takes an optional `footer` widget. With a cover it
  returns a `Card` (clipped, no outer margin of its own beyond the page's
  padding) holding the cover band, then the rows, then the footer.
  Without a cover it draws the rows as today and the footer below them,
  so a page passes the same footer either way.
- The band inside the card is a plain `CoverBand` with the trip name and
  a tap to open the photo; the card's own shape rounds and clips it,
  as on the dive header (no separate `ClipRRect`).
- The story's Trip page passes its totals as the footer when the story
  has dives, instead of drawing them separately below the header block.
  Being inside the header's frame, the totals give way to the header
  editor while that card is open, as the dive header's stats do.
- Unlocked with no rows to show and a cover, the card still holds the
  rows' pencil, as the band-plus-rows column does today.

## Range

- Long resort or location values wrap inside the card's `Wrap`.
- Totals keep their `FittedBox` values, so a long runtime ("312h 05m")
  fits a phone width.
- A trip with no dives: no totals, the card holds band and line only.

## Left to the builder

Padding inside the card (from `Spacing`), and the test layout.
