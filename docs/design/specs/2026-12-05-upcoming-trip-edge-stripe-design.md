# Upcoming trips marked with an edge stripe

## Why

A diver scanning the trip list wants a clear way to tell trips still ahead
from trips already taken. Today the list already splits them under
"Upcoming" and "Past" headers and puts a countdown line over each upcoming
trip, but the cards themselves look identical. Once the header scrolls out
of view, or in the compact and dense views, nothing on the card says which
side of today it sits on.

## Goals

- Every upcoming trip row carries a coloured stripe down its leading edge,
  in the detailed, compact and dense list views and in Table view. Table
  view has no section headers, so there the stripe is the only mark
  (added 2026-12-05 after review).
- Past trip rows are unchanged.

## Non-goals

- No change to the section headers, the sort order or the countdown banner.
- No new setting or toggle.
- No change outside the trip list (trip picker, dashboards, detail page).

## Anti-goals

- The mark must not read as a selection state or a warning, so it does not
  use the selection fill or `StatusColors`.
- Past trips, which are most of a long log, must not lose any legibility.

## Approaches

| Approach | Trade-off |
| --- | --- |
| A. Tinted card fill | Loudest, but in the dense view a pale fill reads like the selected row |
| **B. Leading-edge stripe (chosen)** | Clear in all three views, never confused with selection or alerts; quieter than a fill |
| C. Mute past trips | Upcoming stands out only by dimming the majority of the log |

B was chosen on 2026-12-05.

## Design

- **Which trips:** those where `Trip.isUpcoming` is true, the same test that
  places a trip in the Upcoming section. That includes a trip in progress
  (its end date has not passed), which matches the section it sits in.
- **Colour:** the trips feature accent, the same one the detailed tile's
  avatar uses (`resolveFeatureAccent(..., featureId: 'trips')`), falling
  back to `colorScheme.primary` when the theme gives no accent. So the
  stripe follows every theme preset in light and dark. (My call.)
- **Shape:** a stripe a few logical pixels wide on the row's leading edge,
  so it flips to the right edge in right-to-left locales. On the detailed
  and compact cards it is clipped to the card's rounded corners; on the
  dense row it runs the row's full height. (My call.)
- **Selection:** the selected-row fill still applies; the stripe stays
  visible on top of it.
- **Table view:** the stripe sits on the pinned part of the row, so it stays
  put when the table scrolls sideways (the scrolling part when nothing is
  pinned). A selected or highlighted table row is filled solid with
  primaryContainer, against which the trips accent falls below 3:1 on some
  dark presets, so on those rows the stripe takes the primary colour
  (decided 2026-12-05).
- **Side trips:** an upcoming side trip's indented card carries the stripe
  too, on the card itself, inside the branch arrow. A side trip goes by its
  own dates: one that has ended carries no stripe, even when it is listed
  under a larger trip in the Upcoming section (decided 2026-12-05).
- **Accessibility:** the stripe is decoration. It adds no semantics, because
  the section header and the countdown banner already say "upcoming" in
  words. Table view has neither; there the date columns carry it, as they
  did before.

## Left to the builder

- Whether the stripe is one shared widget or a decoration helper, and the
  exact width taken from the spacing scale.
- Contrast: the stripe is a graphic and needs 3:1 against the card surface on
  every preset; a test should hold it to that, as the theme tests do for
  other roles.
