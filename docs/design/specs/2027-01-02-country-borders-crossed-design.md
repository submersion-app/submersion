# Country borders crossed (issue #4850)

A card on Insights > Geographic, below Countries Visited, modelled on the
geocaching statistic in the issue: one row per year, one flag per change of
country between consecutive dives.

## Behaviour

- Each year starts with the country of its first dive, even when the previous
  year ended there. The screenshot in the issue does the same.
- Another flag is added whenever a dive's country differs from the one before.
- Oldest year first. Years without a country have no row.
- The card follows the Insights filter and `DiveStatsScope`, like its
  neighbours.
- Flags wrap at every width. Tapping does nothing; the tooltip names the
  country, and each row has one screen reader label.

## Structure

- `domain/country_crossings.dart`: the pure rule, from ordered rows to years.
- `data/repositories/insights_repository_country_crossings.dart`: one query
  for dives with a site country, in dive order. No schema change.
- `presentation/widgets/country_crossings_card.dart`: the card.

## Decisions

| Question | Chosen | Rejected, and why |
| --- | --- | --- |
| Dive without a country | Skipped | Breaking the run: two dives in one country would show its flag twice |
| Country text with no known code | A question mark with the text as tooltip; compared by folded text (`countryLookupKey`) | Dropping it: the crossing would be lost |
| Same country spelt differently | Compared by ISO code (`siteFlagCode`) | Comparing text: "Mexico" and "México" would read as a border |
| Same country, one site with a code and one without | Compared by name, with every name the run of dives goes by, whichever dive brings it | By code alone: "Korea" typed beside a geocoded "Korea" would read as a border |
| Countries Visited groups by stored text, this card by country | Left as it is | Changing that card: its rows filter the dive list by the stored text |
| Order of dives | Entry time, else the dive's date, as the dive list orders them | `dive_date_time` alone: disagrees with the list when the two differ |
| Same start on several dives | Dive number, then id | Id alone: date-only imports would be shuffled |
| Name of a known country | In the app's language | The stored text: one country could carry two names, or a bare code |
| "N/A", "Unknown", "null" or "-" as the country, in any of the app's languages | No country | A question mark: it would invent two crossings |
| Flag switches in Appearance | Not applied | Applying one: the card would be empty, and the switches cover flags beside names |
| Many flags in a year | All shown, wrapped | "+N": the sequence is the content of the card |
