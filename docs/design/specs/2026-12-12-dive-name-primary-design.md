# Dive name as the primary title (issue #5470)

## Intent

Divers who name their dives (course dives, the third dive at the same wall)
only see that name on the dive's own page. Every list shows the site alone,
so "Deep Dive #3" and "Deep Dive #4" at San Francisco Wall look identical.
The name should lead wherever a dive is listed, with the site close by.

## Goals

- A named dive shows its name as the title and its site on the line below,
  on every card surface built on `DiveListItem`: the Dives tab (detailed,
  dense, compact), global search, Home Recent dives, trip pages and the site
  page's dive list.
- Unnamed dives render exactly as today.
- A card whose title slot is "Dive Name" also gains the site line, instead
  of losing the site.
- Dashboard one-line labels (latest profile, latest vs average, on this day,
  waiting for download, and the Last dive key number) prefer the name and
  fall back to the site.
- Screen readers hear the name first, then the site.

## Non-goals

- No settings migration and no new `DiveField`; stored card configs stay as
  they are.
- Table view is unchanged (Dive Name is already an optional column).
- Map markers, calendar and other non-card surfaces are out of scope.

## Anti-goals

- An empty title line for a blank or whitespace-only name: the rule uses
  `effectiveName`, never raw `name`.
- Cards for unnamed dives changing height or content.

## Approaches

1. **Shared title-lines helper in both card widgets (chosen).** A pure
   function takes the dive's effective name, its site name and the title
   slot field, and returns the primary title and an optional site line.
   `DiveListTile` and `CompactDiveListTile` both call it. Applies to every
   named dive automatically, with no stored data touched.
2. **Change the default title slot to Dive Name.** Rejected: it rewrites
   saved settings, and the project's rule is that a default change reaches
   fresh databases only, so existing divers would never see it.
3. **New "Name and site" title field.** Rejected: a new option across every
   field picker, the table and l10n, and still opt-in.

## Design

- Rule: when the title slot is Site Name (the default) or Dive Name, and the
  dive has an effective name, the title is the name and a secondary line
  shows the site (nothing when the dive has no site). Otherwise the title
  resolves as today and there is no site line.
- The site line uses the secondary text colour at the card's body size, and
  carries the site's country flag, which moves off the title.
- Detailed card order: name, site, location line, date. Compact card order:
  name, site, stats line; the date and badges stay on the right.
- The site page keeps the site line too (one card design everywhere; the
  maintainer confirmed this).
- Dashboard panels use `effectiveName ?? site name` for their label.
- The tile semantics label adds the name before the site when there is one.
- Named cards are one line taller; the lists have no fixed item extent, so
  nothing else changes.

## Left to the builder

- Exact text styles and spacing, from the UI conventions APIs.
- Whether the helper lives beside `dive_title.dart` or the tiles.
- Test coverage at both ends: a long name, a dive with no site, a blank name,
  each view mode, and phone and desktop widths.
