# Insights map, step 2: more measures and categories

Date: 2026-12-18. Targets v1.8.9. Step 2 of the Insights map program
(umbrella issue #5870). Builds on step 1 (issue #5871, PR #5875), whose
design is `docs/design/specs/2026-12-18-insights-map-design.md`.

## Intent

Step 1 gave the Insights map a Sites layer whose bubbles are sized by one
thing and coloured by another. Its choices cover depth, temperature, rating
and six dive categories. Step 2 widens those choices so a diver can see on
the map where their money went, where the life is richest, which places they
have not been back to, how this past year differs from the one before, what
the tide was doing, and where a tag, a course, a custom field or a piece of
gear shows up.

The diver's reason for the program: another tool to see their data in
different ways, and against things only a map can show.

## Goals

Every item becomes a choice in the Sites layer's existing Size by or Color
by list. No new layer, no page, panel or legend restructuring.

| Item | Kind | A site's value |
| --- | --- | --- |
| Species seen | Color by measure, Size by | Distinct species sighted on the site's dives |
| Spent per dive | Color by measure | Money landed on the site / its dives with money behind them |
| Money spent | Size by | Money landed on the site |
| First visit | Color by measure | Date of the site's first dive |
| Last visit | Color by measure | Time since the site's last dive |
| Last 12 months against the 12 before | Color by measure, two-sided | Dives in the last 12 months minus dives in the 12 before |
| Tide state | Color by category | Most common tide state at dive time |
| Tag | Color by category | Most common tag |
| Custom field | Color by category, with a field picker | Most common value of the picked field |
| Training course | Color by category | Most common course |
| Gear used | Color by measure, with an item picker | Share of the site's dives that used the picked item |

All of them follow the Insights filter and saved groups, as step 1's
choices do: a site's value is read from the dives the filter lets through.

## Non-goals

- New layers. Gear footprint, spending and the rest are Sites choices.
- Converting between currencies. Amounts never add across currencies.
- Saving choices between sessions (step 1's call: session only).
- Spending for dives with no site or at a site the map cannot draw. That
  money stays off the map, as those dives do.
- A time slider or period picker for the 12-month comparison (step 6 brings
  time controls).

## Anti-goals

- A bubble that shows a total in one currency built from several.
- A colour that implies a site is "missing data" when the diver simply did
  not do the thing (a site with no course dives is not broken data).
- Shares or totals that change with the filter in a misleading way: a
  trip's money is shared over all the trip's dives, never only the filtered
  ones, so filtering cannot inflate a dive's share.

## Constraints

- Step 1's layer catalogue and Sites layer contract stay as they are; the
  new choices extend `SiteMapSizeBy`, `SiteMapMeasure`, `SiteMapCategory`
  and the values a site carries.
- Merged bubbles must combine correctly: counts and money add, first visit
  takes the earliest, last visit the latest, species take the union, a
  share is recomputed from added numerators and denominators.
- A 15,000-dive log with thousands of sites stays one row per site per
  query, like step 1.
- Units follow the diver's settings; money uses the app's currency
  formatting.
- All strings are localized in the 12 ARB files.

## Approaches

**Chosen: extend the Sites layer's lists.** Each item is a new Size by or
Color by entry. The step's theme ("more measures and categories") and step
1's catalogue both point here, and it keeps the panel and legend unchanged.

Considered:

- **Separate layers per item** (a Spending layer, a Gear footprint layer).
  More switches, overlapping bubbles at every site, and legend blocks that
  repeat the Sites legend. Rejected.
- **Gear as most common item.** Divers use the same kit everywhere, so every
  bubble would take the same colour. Rejected for a picked item's share.

Spending (the diver's pick): **dive costs plus trip money shared across the
trip's dives.** Considered and rejected: a dive's own cost only (exact, but
liveaboard fares and packages never reach the map), and leaving spending for
a later step.

Last 12 months against the 12 before (the diver's pick), rather than this
calendar year against last, which starts nearly empty every January.

## Data

### Read with the site aggregate (step 1's query)

The existing one-row-per-site query gains:

- `first_dive`: MIN of the dive date.
- `last_dive`: MAX of the dive date.

### The 12-month comparison

Its own query, fetched only while chosen: siteId to (dives in the last 12
months, dives in the 12 before). It reads the Insights filter **without its
date range** and with every other part of it, plus the statistics scope
step 1 uses (excluded and planned dives do not count). A date range set to
"this year" would otherwise empty the earlier period and paint every site
as "more than before". The diver's pick. Bubbles still come from the full
filter, so only sites in scope are drawn; the legend says the comparison
ignores the date range whenever one is set.

"Now" is passed in as a parameter (the provider's clock), so tests pin it.
The last 12 months run from the same date one year before now up to now;
the 12 before run from two years before now up to one year before.

### Read on demand, only while chosen

Each is its own provider, fetched only while its choice is selected, like
step 1's category counts.

- **Species:** siteId to the set of species ids sighted on the site's dives
  in scope. A set, not a count, so a merged bubble takes the union.
- **Money:** for one currency, siteId to (amount, dives with money behind
  them). Sources, as the Dive spending report uses them (issue #5286):
  - each paid `trip_costs` line belonging to the diver,
  - each `trip_cylinder_events` fill with a cost,
  - each dive's own `cost`.

  A trip's money (lines and fills) is split evenly across the trip's logged
  dives, where a side trip's dives count toward its parent trip, as the
  report counts them. The split is over all the trip's dives, never only
  the filtered ones. A dive's share plus its own cost in that currency is
  the money it carries. A dive "has money behind it" when it carries any.
  A null currency means the diver's default currency.

  Which dives land money on a site: the Insights **view filter only**, not
  the statistics scope, as the spending report counts them ("a dive left
  out of the averages still cost what it cost"). A dive ticked "exclude
  from statistics" still lands its money at its site. Planned dives never
  happened and land nothing. The diver's pick. Money only shows on sites
  the aggregate query returns: a site whose only dives are excluded has no
  bubble, so its money stays off the map.
- **Currencies present:** the currencies that have any money landed on an
  on-map dive in scope, largest total first. The money choices default to
  the diver's default currency when it has money, otherwise to the largest.
- **Gear:** for one equipment item, siteId to dives in scope that used it
  (`dive_equipment`). The share's denominator is the site's dive count.
- **Gear items present:** the items used on any on-map dive in scope, most
  dives first, for the picker.
- **Custom field keys present:** the keys set on any on-map dive in scope,
  most dives first, for the picker.

### Categories (step 1's category counts)

New keys for the existing per-site key-count query:

- **Tide state:** `tide_records.tide_state` (rising, falling, slackHigh,
  slackLow). A dive with no tide record counts as no value. Fixed legend
  order: rising, slack high, falling, slack low.
- **Tag:** `dive_tags.tag_id`. A dive with several tags counts once under
  each, as dive type does; a dive with none counts as no value. Labels are
  tag names. Colours come from the categorical palette by rank, not from
  the tag's own colour, so the map's colours stay one system.
- **Custom field:** the picked key's `field_value`, trimmed; an empty value
  or no row for the key counts as no value. Ranked by dives.
- **Training course:** `dives.course_id`, labelled by course name. A dive
  with no course counts as no value; the legend calls that "No course
  dives", not "No data".

## Sites options

- Size by gains **Species seen** and **Money spent**.
- Color by's Measures group gains **Species seen**, **Spent per dive**,
  **First visit**, **Last visit**, **Last 12 months against the 12
  before** and **Gear used**. Its Categories group gains **Tide state**,
  **Tag**, **Custom field** and **Training course**.
- A second row appears under Color by when the choice needs one:
  - **Field** for Custom field (keys present, most used first).
  - **Item** for Gear used (items present, most used first).
- A **Currency** row appears while Spent per dive or Money spent is chosen
  and money exists in more than one currency.
- A picker with nothing to offer (no custom fields, no gear logged, no
  money) shows its choice disabled in the Color by or Size by list with a
  short reason line, rather than an empty picker.

The extra rows' choices are session only, like the rest. Size by and Color
by share one Currency choice, so Money spent and Spent per dive always read
the same currency.

## Scales and legend

- **Species seen, Spent per dive, Gear used:** step 1's five quantile
  classes on the sequential ramp. Gear used is a percentage.
- **First visit:** quantile classes over the date; the legend shows years
  ("2014–2017"), or months when every first visit is within two years.
- **Last visit:** quantile classes over time since; the legend shows spans
  such as "Under 1 month", "1–6 months", "2–5 years". Recent is the
  strongest step of the ramp.
- **Last 12 months against the 12 before:** a two-sided scale. More dives
  than before in one hue, fewer in another, no change in a neutral middle;
  classes are symmetric around zero so +3 and -3 sit at matching strength.
  A site with no dives in either period is "No dives in either period", in
  the no-data grey.
- **Money:** amounts formatted in the chosen currency; the legend's title
  names the currency.
- **Size by Species seen and Money spent:** step 1's bubble area rule.
- The site card shows the chosen value for the site, formatted as the
  legend formats it.

## Edges

- No species logged, no money, no tags, no courses, no tide records: every
  bubble is the no-value grey and the legend says so in the choice's own
  words.
- A trip with money and no logged dives: its money lands nowhere.
- A trip whose dives are all off the map: its money stays off the map.
- One currency only: no Currency row.
- A picked gear item or custom field key that disappears from scope after a
  filter change falls back to the first one present.
- 15,000 dives and 3,000 sites: each query stays one row per site (or per
  site and key).
- A merged bubble: first visit is the earliest of its sites, last visit the
  latest, species the union, money and counts summed, share and per dive
  recomputed from the sums.

## Testing

- Repository tests per query: the four new aggregate columns (with a pinned
  now), species sets, money with trip sharing (side trips, filter not
  inflating shares, several currencies, planned lines ignored), gear counts,
  the four new categories, the picker lists.
- Domain tests: combining the new values across merged sites, the
  two-sided class breaks, the visit spans.
- Widget tests: the new list entries, the extra rows appearing and
  disappearing, the legend for each new kind, the card's value line.

## Left to the builder

- The two-sided ramp's colours, within the map palette's rules: out of the
  blues of water, readable without telling the hues apart, a neutral
  middle.
- How the on-demand values join the aggregates for painting (a patch per
  site, or extra fields on the site values).
- Exact class-boundary rounding for dates and spans.
- First visit's ramp direction.
- Whether assembly parts (gear used through a set or a parent item) appear
  in the gear picker, as long as a part's share counts the dives it was on.
- When the "present" lists load, as long as an empty one shows its choice
  disabled with its reason rather than an empty picker.
- Query shapes, as long as each stays one row per site (or per site and
  key) and reads the filter like step 1.

## Decisions

- All eight items become Size by or Color by choices on the Sites layer.
  The design's own call; the diver saw the sorting and did not change it.
- Spending: trip money shared evenly across the trip's dives plus each
  dive's own cost. The diver's pick.
- One currency at a time; a Currency row only when there is more than one.
- Gear shows the share of dives that used one picked item, not the most
  common item.
- This year against last compares the last 12 months with the 12 before.
  The diver's pick.
- Money from a dive excluded from statistics still lands at its site (view
  filter only, as the spending report). The diver's pick.
- The 12-month comparison ignores the filter's date range and keeps its
  other parts. The diver's pick.
