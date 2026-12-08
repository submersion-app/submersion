# Home banner search as an icon

## Intent

The Home welcome banner's search pill ("Search dives, sites..." with the
Cmd/Ctrl+F hint) is more than the banner needs. On desktop, search becomes the round
magnifying-glass button at every width, so the banner reads simpler.

## Today

- Desktop banner row 960 points or wider: a pill up to 300 wide right of
  the stats, the stats capped at 420 and the greeting at 320.
- Narrower desktop: greeting and stats share the row, a search icon sits by
  the logo.
- Phones and tablets: no search in the banner.

## Design (approved in chat)

- Every desktop width shows greeting, stats spread in the middle, search
  icon, logo. The pill goes. From a 960-point row the greeting keeps its
  own width up to 320 points, so a name wraps no sooner than it did beside
  the pill; below that it shares the row with the stats, a third to two
  thirds, so they stay legible (code review rounds 1 and 2).
- Phones and tablets keep today's banner, with no search. Approved first
  with the icon on phones too, then changed after the screenshots: on a
  390 to 400 point phone the button left about 150 points for the greeting,
  so "Good morning, Alex!" wrapped, the stats line was cut and the pinned
  banner grew a line. The maintainer chose to leave the icon out where
  there is no room, as today.
- The icon keeps opening global search with the caret in its field (same as
  the nav entry and Cmd/Ctrl+F). Its tooltip carries the shortcut where
  there is a keyboard: "Search dives, sites... (Cmd+F)" style, from the
  localized `dashboard_hero_searchWithShortcut` and the existing
  `shortcutLabel`.
- `HeroSearchButton` keeps only the icon form; the pill code, its sizing
  constants and their tests are removed.

## Approaches

1. Icon everywhere, reusing the narrow-desktop row (picked): smallest
   change, one layout to maintain.
2. Keep the wide-desktop stats capped beside the greeting and float the icon
   at the far right: leaves an empty stretch of ocean; no gain.

## Non-goals

No change to the search page, the nav entry or the shortcut itself.

## Checks

Desktop widths from 800 to 1600, text scale 1.6 at 800 to 1160, a phone
banner with no search at 400 and 500, light and dark ocean.
