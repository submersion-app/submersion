# Site dives with profiles, and "Media from dives"

Date: 2026-12-04. Release: v1.8.8.

## Intent

On a site's page, the "Dives at this Site" card shows a count, four
statistics and a "View all N dives" button. To see the dives themselves the
diver has to leave the page for the Dives tab. The diver wants to see the
dives on the site page, with their profiles.

The card gains two parts:

1. An overlay chart of every dive's profile at the site. It answers "what is
   a usual dive here, and how does this one compare?", which only a site page
   can answer.
2. A list of the site's dives, drawn with the Dives list's own rows (mini
   profile included), newest first.

Separately, the "Photos from dives" card is renamed "Media from dives": it
also holds videos.

## Goals

- A diver sees the site's dives and their profiles without leaving the page.
- The overlay shows the usual profile at the site as a band, and one
  highlighted dive against it.
- Works for a site with 1 dive and a home site with 400+, on phone and
  desktop widths.
- Every depth and time label follows the active diver's unit settings.

## Non-goals

- No new filtering, sorting or bulk actions on the site page. "Open in Dives"
  still opens the Dives tab filtered to the site for those.
- No change to the statistics rows or the 3D terrain button.
- No new repository SQL for profiles.

## Anti-goals

- An estimated outline (dive with no samples) must never appear in the
  overlay, where it would read as a recorded dive.
- Opening a site page must not load every dive at the site, or every dive's
  full-resolution samples.
- The count on the card and the list must never disagree.

## Approaches considered

1. **Reuse the Dives list's data, draw with a custom painter (chosen).** One
   site summaries query feeds both halves. The band draws from the
   downsampled profiles in `batchProfileCacheProvider` (up to 120 points a
   dive, via `getBatchProfileSummaries`), fetched through
   `diveProfileBatcherProvider`. The highlighted dive loads its
   full-resolution profile through `diveProfileProvider`, so the line being
   compared is exact. No new SQL; the list and the site card share the cache.
2. **A new site-profiles query at higher resolution.** Smoother band, but new
   SQL that resamples up to 200 dives' raw samples on every page open.
   Heavier at busy sites for a band that looks much the same.
3. **fl_chart with one series a dive.** Built-in axes and touch, but 200
   series are slow to build and hit-test and re-lay out on every highlight.

The diver picked 1.

## Design (decided with the diver)

### Card layout

"Dives at this Site" keeps, in order: the title row with the 3D terrain
button, the dive count line, the statistics rows. Below them, when the site
has at least one dive:

1. The overlay chart.
2. The dive list: the newest 5 dives.
3. A footer: "Show all N" (expands the list in place) and "Open in Dives"
   (the existing `openDiveList` with `DiveFilterState(siteId:)`). With 5 or
   fewer dives, only "Open in Dives".

The old "View all N dives" button is replaced by that footer. A site with no
dives shows only the count line, as today.

### Overlay chart

- Every dive is drawn as a faint line in one neutral colour (low opacity), so
  lines pile into a darker band where dives agree. Outliers stand apart.
- One dive is highlighted in the accent colour, drawn on top, with a label:
  dive number, date, max depth, runtime. The label opens that dive. As
  built, the label is a chip under the plot rather than on the line, so it
  never covers the band and needs no edge clamping.
- On open, the newest dive is highlighted.
- Tap or click near a line to highlight it (nearest line to the pointer).
- On desktop, hovering a row in the list highlights that dive's line.
- X axis: time from entry, 0 to the longest drawn dive's runtime. Y axis:
  depth, 0 at top, down to the deepest drawn dive. Labels in the diver's
  units.
- The band draws the dives the statistics rows describe: dives excluded from
  statistics, planned dives and drafts (open or closed) are not drawn and are
  never the default highlight, so a pool or training dive does not shape
  "the usual dive here". They still appear in the list. (Builder-check call,
  confirmed by the diver.)
- At most the newest 200 of those dives are drawn. When there are more, a
  note: "Newest 200 of 412", where 412 is `SiteDiveStatistics.diveCount`
  (the statistics-scoped count, which already exists).
- Dives with no samples are not drawn. Their rows in the list show the faded
  estimated outline, as in the Dives list.
- A site with one dive with samples draws just that dive, highlighted.
- A site whose dives all lack samples shows no chart (the list still shows).

### Dive list

- Rows are `DiveListItem` forced to the detailed card
  (`viewMode: ListViewMode.detailed`), so every row has its mini profile even
  for a diver whose Dives list uses compact cards (the compact tile has no
  profile). The detailed card's own settings (slots, extra fields) still
  apply. Each row opens its dive (`/dives/<id>`). (Decided by the diver.)
- The list holds every dive in the logbook at the site, as the Dives tab
  filtered to the site shows them: excluded, planned and draft dives
  included, with their usual badges and chips.
- Newest first, entry time order as the Dives list sorts by date.
- "Show all" pages further rows in (50 at a time) rather than loading every
  dive at once. "Show less" returns to 5. Page state only: every visit opens
  on 5.

### Rename

"Photos from dives" becomes "Media from dives" everywhere it appears:
`media_siteDivePhotos_title`, `media_siteDivePhotos_titleWithCount`, the
display-options entry (it uses the title key) and
`siteDetailSection_divePhotos_description` ("Media from the dives logged at
this site"). All locales are updated, not only English. Keys stay as they
are, since renaming keys churns every locale file for no visible gain; the
builder may decide otherwise.

## Constraints

- The count line and "Show all N" switch from `siteDiveCountProvider` to the
  existing unscoped `getDiveCount(filter: DiveFilterState(siteId: id))`, the
  same population `getDiveSummaries` lists and "Open in Dives" opens. Today
  `siteDiveCountProvider` applies `DiveStatsScope` (through
  `_diveAggregatesBySite`), so "View all 47 dives" could open 52; the
  comment in `_buildDiveStatisticsSection` claiming it is unscoped is wrong
  and goes. The count line rises at sites with excluded, planned or draft
  dives. (Decided by the diver.) `siteDiveCountProvider` was to stay for
  its other readers; building it showed the only other one was
  `SiteListNotifier`'s invalidation, so it was removed and that
  invalidation now refreshes the new providers.
- The chart and the first rows share one
  `getDiveSummaries(filter: DiveFilterState(siteId: id), limit: 200)` read,
  newest first. The chart filters it in memory to the statistics scope
  (`excludedFromStats`, `isPlanned`, `isDraft` on the summary), so it needs
  no second query. At a site where more than 200 recent dives are
  out of scope, the band draws fewer than 200; acceptable.
- Profiles reach the cache through `diveProfileBatcherProvider.load(ids)`,
  which merges safely with the Dives list's own loads (#3506).
- The painter draws in two layers so a highlight change repaints only the
  top: band in one `RepaintBoundary`, highlight and label above it.
- Colours, type, spacing and radii come from the APIs in
  `docs/developer/ui-conventions.md`.
- `site_detail_page.dart` is 2400 lines: new code goes in new files (a card
  widget under `lib/features/dive_sites/presentation/widgets/`, the painter
  beside it, providers in `providers/`), and the page calls the card.
- The card stays the `diveStatistics` section; its id, icon and place in a
  saved order do not change.

## Left to the builder

- Exact hit-test tolerance for picking a line, and how the label avoids the
  chart edges.
- Whether the band's opacity scales with the number of lines drawn.
- Provider shapes and file split, within the constraints above.
- Test structure (painter geometry unit tests, provider tests, widget tests
  for few and many dives, empty and all-estimated sites).
