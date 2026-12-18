# Dives by body of water (Insights and dive filter)

Issue: #5580

## Problem

A diver can rank their dives by country and by region on the Insights
Geographic dashboard, and a row opens the dives behind it. Sites also record a
body of water ("Red Sea", "Lake Zurich"), but nothing counts dives by it, and
the dive filter cannot select dives by it either. The site list can group by
body of water, yet its group headers count sites, not dives.

## Goal

1. A **Bodies of Water** card on Insights > Geographic: one row per body of
   water with its dive count, under the Insights filter, ten rows with
   "Show all" for the rest, like the country and region cards.
2. Tapping a row opens exactly the dives it counted in the dive list.
3. Dives can be filtered by body of water: `site.bodyOfWater` becomes a query
   field, so the query builder and typed queries can name it.

## Design

### Query field

`siteQueryEntity` gains a text field `bodyOfWater` on column `body_of_water`,
trimmed with `dartWhitespaceSqlChars` exactly like `country` and `region`, so
a value with a stray CR or no-break space still matches and a blank one reads
as empty. Label key `query_sites_bodyOfWater`, added to every ARB file and to
the generated `query_label_lookup.dart` (via
`scripts/codegen/gen_query_label_lookup.py`). Dive queries reach it as
`site.bodyOfWater` through the existing dive-to-site relation.

### Repository

`InsightsRepository.getBodiesOfWater({diverId, limit = 10, filter})`, modelled
on `getRegionsExplored`:

- joins `dive_sites` to `dives`, applies the diver filter and the Insights
  filter (`_diveFilter`, which carries the statistics scope);
- skips sites whose trimmed body of water is blank;
- groups on `unicode_lower(TRIM(body_of_water, dartWhitespaceSqlChars))`,
  shows `MIN` of the trimmed spelling, orders by dive count descending;
- `limit: null` returns every row.

### Drill-through

`bodyOfWaterDivesFilter(scope, bodyOfWater)` in `insights_dive_filters.dart`
ANDs `site.bodyOfWater = <name>` onto the Insights scope, as
`countryDivesFilter` does. The page opens it through
`openFilteredChartDives`, labelled "Bodies of Water: <name>".

### UI

A new `StatSectionCard` between Regions and Trips, built like the countries
card: title, subtitle, a screen-reader summary, `ExpandableRankingList`,
loading spinner, error and empty states. No new widgets, no new styling.

### Documentation

`docs/user/statistics.md`: the Geographic row names bodies of water.

## Decisions

Cross-examined before implementation; each question, the choice, the
rejected alternative and why.

1. **Group by body of water alone, or per country like regions?**
   Alone. Seas and large lakes cross borders (Red Sea: Egypt, Sudan, Saudi
   Arabia; Lake Constance: three countries), and the issue asks how many
   dives were made in each body of water. Splitting by country would show the
   Red Sea three times. Rejected: the region model (name plus country).
   Accepted cost: two unrelated lakes that share a name in different
   countries merge into one row; the opened dive list still shows exactly the
   dives counted, so nothing is miscounted, only lumped.
2. **Case and whitespace.** Same folding as country and region
   (`unicode_lower` on the Dart-whitespace trim), because the drill-through
   query compares text case-insensitively on the same trim. Otherwise a row's
   count and the list it opens would disagree (#2623, #3032).
3. **Field key and aliases.** `bodyOfWater`, no alias. `water` would read as
   the dive's water type (`waterType`), and `sea` is wrong for lakes and
   quarries. Rejected: aliases.
4. **Free-text place search.** Not extended. Typing "Red Sea" into the dive
   search resolving to the body of water would need the name index
   (`name_index_loader.dart`) and its place ranking, a larger change with its
   own ambiguity (a region called "Red Sea" exists in some logs). The query
   field covers the filtering the issue asks for. Follow-up if wanted.
5. **Site list group headers counting dives.** Out of scope; the Insights
   card is the place for dive counts and it honours the Insights filter.
6. **Card position.** After Regions, before Trips: it is geography, and trips
   are not.
7. **Finding the card.** The Insights list tile for Geographic read
   "Countries & regions", which hides the new card from a diver looking for
   bodies of water. Its subtitle now reads "Countries, regions & waters" in
   every language. Rejected: a separate Insights category for one card.
8. **Ties.** Rows with the same dive count rank by name, so the order and
   the "Top:" summary do not change between loads. The sibling country and
   region rankings have no tie-breaker; left as they are, out of scope.
9. **Plural in the summary.** The screen-reader summary keeps the plain
   `{count}` placeholder of the country, region and trip summaries ("1 bodies
   of water"). A plural form only here would be inconsistent; worth a
   separate pass over all four.
10. **Extremes.** Zero bodies of water shows the empty message; hundreds of
   rows are handled by `ExpandableRankingList` (ten, then Show all); long
   names ellipsise in the existing row widget.
