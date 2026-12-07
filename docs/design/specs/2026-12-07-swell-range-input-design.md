# Swell range input: design

Date: 2026-12-07
Release: v1.8.8
Issue: #5197

## Problem

A dive's waves are logged as one number, `dives.swell_height` in metres.
Almost nobody measures wave height. Divers judge it ("a bit of chop",
"flat"), and older paper and software logbooks rarely recorded it at all.
Asking for a number makes the diver invent precision or leave the field
blank. The reporter asks for the visibility treatment: pick None, Small,
Medium or High, with the exact number still available for those who know
it.

## Background

Visibility solved the same problem in #3226 (spec
`2026-10-10-visibility-range-input-design.md`, schema v278): a Range |
Precise switch, band chips whose pick is saved as the metres the band
covers, and two range columns beside the measured one. The rule it follows,
and this design keeps, is: store metres, derive the word.

Visibility needs a per-diver scale because "good visibility" depends on
where you dive. Wave height does not: a metre of swell is a rough shore
entry anywhere. So swell uses fixed bands, and there is no settings screen.

## Goals

- Log waves with one tap on a word, from the dive's Conditions card and from
  bulk edit.
- Keep the precise number for divers who measure or copy it from a forecast.
- Every reader of swell today (detail card, dive list columns, table editor,
  filters, Insights, exports, merge, sync, agent access) handles a range dive
  honestly: it shows the range, never an invented number.

## Non-goals

- A per-diver calibration of the bands.
- Free-form low and high entry.
- Rules setting a range. A rule action that sets swell writes a precise
  number (see Rules below).
- Backfilling existing dives. A dive with a number keeps it.

## Anti-goals

- Writing a band's midpoint into `swell_height`. That is the invented
  precision the issue complains about, and nothing could tell it from a
  measurement later.
- Re-saving a dive for some other reason rewriting its swell.

## Bands (decided)

Fixed edges, after the Douglas sea scale, in metres. Low end inclusive, high
end exclusive, matching visibility.

| Band | Range | Douglas equivalent |
| --- | --- | --- |
| None | under 0.1 m | calm |
| Small | 0.1 to 0.5 m | smooth |
| Medium | 0.5 to 1.25 m | slight |
| High | 1.25 m and up | moderate and above |

**A precise value is banded as shown on screen (decided).** The value is
first rounded to the precision swell is displayed at, in the diver's depth
unit (one decimal), then compared with the edges converted to that unit and
rounded the same way. So the word always agrees with the chip captions the
diver sees: 4.1 ft is High because High reads "4.1 ft+", and 0.05 m, shown
as "0.1 m", is Small. This is the rule Insights' `bandIndexOf` already
applies. One function in the domain owns it (taking the depth unit), and the
row caption, the display formatter and Insights all call it. A chip's saved
range keeps the exact metre edges; only the banding of a typed number
rounds.

Feet users see the same ranges converted at the precision depth already uses
for swell (one decimal): "1.6-4.1 ft".

## Approaches (decided: two range columns)

1. **Two range columns, like visibility (chosen).** `swell_min_meters` and
   `swell_max_meters` beside `swell_height`. Every reader learns about ranges
   the way visibility's did, so there is one proven pattern to copy, and if
   the edges change one day, old dives keep the metres they were saved with.
   The most work.
2. **One word column** (`swell_band` text, metres from a code table).
   Simpler storage, but every reader needs the table repeated in SQL, and
   changing an edge would quietly re-mean old dives. Rejected.
3. **Midpoint into `swell_height`.** No schema change; invents precision.
   Rejected (anti-goal).

## Data model

Schema v424 adds two nullable REAL columns to `dives`:

| Column | Meaning |
| --- | --- |
| `swell_min_meters` | Inclusive low end, or null when open below |
| `swell_max_meters` | Exclusive high end, or null when open above |

A dive carries at most one swell shape:

| Shape | Columns set |
| --- | --- |
| Precise | `swell_height` |
| Range | `swell_min_meters` and/or `swell_max_meters` (at least one) |
| None | nothing |

The repository enforces it on every write path that writes `swell_height`
(insert, update, the batch and companion writers that set visibility's range
today): when `swell_height` is non-null, both range columns are written as
`Value(null)`; otherwise the range columns are written as given. As with
visibility, `Value(null)`, not `Value.absent()`, so a companion write never
leaves two shapes. Any writer that only knows the number (rules, the agent's
write family, the table editor, imports of a plain number) therefore clears a
range when it sets a number, and a reader that sees both (an older peer's
sync) treats the dive as precise, as visibility does.

No backfill.

## Domain

`lib/core/domain/swell/`:

- `enum SwellBand { none, small, medium, high }` with fixed edges and two
  pure functions: the band of a typed value (banded as shown, taking the
  depth unit; see Bands) and the band's range.
- `SwellBand? bandForRange(range)`: the band wholly containing a range, or
  null when it crosses an edge. With fixed edges a range saved by a chip
  always matches; null arises only from an imported range.
- A range value object with the shape of `VisibilityRange` (`minM`, `maxM`,
  `fromColumns`, `tryParse`, equality, ordering). **Builder's call:**
  extract the range shape into one shared type both use, or add a small
  swell twin. Prefer the shared type if it does not churn visibility's
  callers; do not rename `VisibilityRange` in place.

`Dive` gains `swellMinMeters` and `swellMaxMeters` with `copyWith` and
`clear...` flags, and a `swellRange` getter, mirroring visibility.

## Editing

### Conditions card (unified editor)

The plain swell number row in `dive_environment_card_editor.dart` becomes a
`DiveSwellRow`, built like `DiveVisibilityRow`:

- A Range | Precise switch, four chips (None, Small, Medium, High), and a
  caption: the range a picked chip saves, or the band a typed number falls
  in.
- The sitting holds swell as one value (`diveSwellField`, a stored-swell
  value of precise metres or a range), replacing `diveSwellHeightField`.
  Whatever was set last is saved; the switch only chooses which input is on
  show, as in the visibility row.
- Tapping the selected chip clears it. Emptying the number clears the
  number; a dive stored with a range goes back to it, as visibility does.
- The number is typed in the diver's depth unit. A number the row put on
  show itself stands for the stored value, so 0.8 m shown as 2.6 ft is not
  rewritten by leaving 2.6 there.

**Which mode a dive opens in:** a precise dive opens in Precise, a range
dive in Range. A dive with no swell opens in the last-used mode, remembered
per device in SharedPreferences under its own key
(`dive_edit_swell_input_mode`), not synced. **My call:** a device that has
never saved swell opens in **Range**, since a word is what the issue says
most divers can give. (Visibility defaults to Precise; that stays.)

### Bulk edit

Bulk edit's swell number field becomes the same Range | Precise control.
Applying writes the chosen shape to every selected dive, under the
one-shape rule.

### Field label

**My call:** the label stays "Swell height" everywhere; the chips are the
new part. (Renaming to "Waves" would touch every surface and locale for no
behavioural gain.)

## Display

One formatter, in the style of `visibility_display.dart`:

- Precise: `0.8 m · Medium` (the band word is new for precise swell, to
  match visibility).
- Range matching a band: `0.5-1.25 m · Medium`; open ends `under 0.1 m ·
  None` and `1.25 m+ · High`, reusing visibility's range strings where the
  wording is the same.
- Range crossing an edge (imported): the range alone.

Used by the detail card's Conditions section, the dive list / field
formatter (`dive_field_formatter.dart`, `dive_field_extractor.dart`), the
table editor column (which shows a range read-only; typing a number writes
a precise value), and the detailed PDF template. Surfaces that show the bare
number without a word today may keep doing so for precise values; they show
a range as a range.

The detail section gate (`dive_detail_section_gates.dart`) counts a range
as "has swell".

## Insights

The swell distribution (`conditions_stats.dart`,
`water_movement_group.dart`) changes its edges from 0.5 / 1 / 2 m (2 / 3 /
6 ft) to the band edges 0.1 / 0.5 / 1.25 m, so its four bars are the four
chips. A precise dive is binned by the shared as-shown banding function
(see Bands), so a bar always agrees with the dive's own word, and the bars
are labelled with the band names. A range dive
counts in its band; an imported range crossing an edge counts in a "Spans
bands" bar, shown only when non-empty, as visibility does. The repository
query reads the two new columns.

## Filters and query language (decided: add one)

Swell is unfilterable today: `DiveField.swellHeight` sits in
`kUnfilterableDiveColumns`, and the query language has no swell field. This
change adds one.

- A `swell` field in `dive_query_entity.dart`, built like `visibility`: the
  value column `{r}.swell_height`, a depth-unit number, with
  `low: '{r}.swell_min_meters'` and `high: '{r}.swell_max_meters'` so a range
  dive matches only when the whole range satisfies the bound (`>= X` when the
  low end is `>= X`; `<= X` when the high end is set and `<= X`; an open end
  never satisfies a bound on that side). The empty check requires all three
  columns null.
- Typed numbers compare as displayed, at swell's one-decimal grain, in line
  with how other depth-unit fields compare in the query language.
- `DiveField.swellHeight` moves out of `kUnfilterableDiveColumns` into the
  column filter map, so the column header offers a filter, with cell filter
  options, filter chips and strings as other numeric columns have.
- The field reaches search, saved searches and Explore through the query
  language with no further work, and rule conditions too (see Rules).

## Rules

Rule **conditions** are query-language nodes, so the new `swell` field makes
swell testable in a rule, with the same whole-range matching: a Medium dive
satisfies `swell >= 0.5 m`. Rule **actions** that set swell keep writing a
precise number, which clears a range by the repository rule. No rules UI
work beyond what the new field brings in by itself.

## Export and import

- **CSV and Excel (decided: add all three):** no CSV or Excel path carries
  swell today. Add Swell Height, Swell Min and Swell Max columns, in depth
  units, placed with the other conditions columns, to the CSV writer, its
  column definitions and the Excel export. A dive fills either Height or Min
  and Max, never both. The Submersion CSV parser reads all three back, and
  the universal CSV import learns them in its dive extractor and built-in
  presets (`tryParse` rejects nonsense ranges; a file with both a height and
  a range keeps the height, as readers do).
- **UDDF:** `<swellheight>` holds one number, so a range dive writes none
  there. Submersion's per-dive `<applicationdata>` carries the range, as
  `uddf_visibility_range.dart` does for visibility, and the Submersion UDDF
  importers read it back, so a backup round-trips.

## Merge, mirror, fill, sync, conflicts, agent access

- `dive_merge_builder` takes the whole swell shape from one source: the
  first dive with a precise value, else the first with a range.
- `dive_mirror_fields`, the sync conflict catalogue
  (`dive_log_fields.dart`), planned-dive fill fields, consolidation fill and
  fill-if-empty treat the three columns as one field.
- Sync: dive rows serialize generically; a payload from a pre-v424 peer
  hydrates both new columns as null. A test confirms it.
- Agent access: the dive document shows the range; the dive write family
  accepts a range the way it accepts visibility's; the generated SQL column
  notes are regenerated.

## Migration

v424 adds both columns with the idempotent column-assert pattern, called
from a rung in `migrations/ladder/rungs_v340_onward.dart` and from the
beforeOpen backstop (in a part file: `before_open.dart` is at the 800-line
guard). Columns go in `lib/core/database/tables/dive_tables.dart`, never in
`database.dart`.

## Testing

- Band edges: banding at and around 0.1, 0.5 and 1.25 m in metres and in
  feet (4.1 ft is High, 1.6 ft is Medium, 0.05 m is Small); `bandForRange`
  for each chip's range and for a crossing range.
- Repository one-shape rule on each write path.
- `DiveSwellRow` widget tests: chip pick saves the band's range, re-tap
  clears, mode switch sets nothing, opening mode per shape, first-use Range
  default, typed number in feet, emptying the number restores a stored
  range.
- Bulk edit applies each shape.
- Formatter output in metres and feet, open ends, crossing range.
- Insights binning in metres, range dives, "Spans bands".
- Query field: bounds with open ends, the empty check, the column filter,
  and a rule condition matching a range dive.
- CSV, Excel and UDDF round trips (precise and range dives); merge takes one shape; pre-v424 sync payload.
- Migration test for v424.

## Left to the builder

- The table editor has no range-cell precedent (its visibility column reads
  only the measured number). Build a read-only range display for swell;
  typing a number writes a precise value.
- The deco-status column denylist in `dive_deco_status_providers.dart` adds
  the two new columns.
- The shared range type question above.
- Exact file split, keeping files under the 800-line guard.
- Strings for the four band names and any new captions, added to every ARB
  file.
