# Visibility scale per water type

Issue: #5212. Release: v1.8.8.

## Intent

A diver has one visibility scale today (Tropical, Temperate, Cold water or
Custom). It decides which measured distance reads as Excellent, Good,
Moderate or Poor. A diver who dives both lakes and the sea cannot set one
scale that is right for both: 10 m in a lake is excellent, 10 m in the ocean
is middling. The issue asks for a scale per water type so the automatic
labels mean the right thing on every dive.

## Goals

- A separate scale for each `WaterType`: salt, fresh and brackish.
- Every place that turns metres into a band uses the scale for that dive's
  water type: dive details, the dive edit form, bulk edit, the Insights
  visibility chart and its drill-down, the Insights Focus factor rows, and
  the Suunto journal import.
- An upgraded logbook reads exactly as before until the diver sets a fresh
  or brackish scale.

## Non-goals

- No per-site or per-trip scales.
- No change to what a dive stores. Dives keep their measured metres, or the
  metre range a band pick saved.
- No change to PDF exports. They print metres and ranges, never band names.

## Anti-goals

- Rewriting any stored setting or dive on upgrade. Existing rows keep their
  values, and the new columns stay null.
- A code path that still reads "the" scale without saying which water type
  it means. That would leave one consumer quietly labelling fresh-water dives
  on the salt scale.

## Approaches considered

1. **New nullable columns on `diver_settings` (chosen).** Each of fresh and
   brackish gets a preset plus three custom thresholds. The four existing
   columns become the salt scale. It fits how every diver setting is stored,
   synced and conflict-resolved: field by field, each with a labelled
   conflict row.
2. **One JSON column holding all three scales.** Fewer columns, but sync
   would treat it as one value: concurrent edits to two different scales
   would conflict, and one would be lost. The conflict screen would show raw
   JSON.
3. **A `visibility_scales` child table.** The cleanest model, but it is a new
   synced entity (serializer, HLC, held references, conflict UI) for three
   fixed rows.

The diver picked option 1.

## Decided

### Data

- Existing columns `visibility_scale_preset`, `visibility_scale_excellent_m`,
  `visibility_scale_good_m` and `visibility_scale_moderate_m` are the **salt**
  scale. They are not renamed.
- New `diver_settings` columns, all nullable, with no default:
  - `visibility_scale_fresh_preset` TEXT
  - `visibility_scale_fresh_excellent_m`, `_good_m`, `_moderate_m` REAL
  - `visibility_scale_brackish_preset` TEXT
  - `visibility_scale_brackish_excellent_m`, `_good_m`, `_moderate_m` REAL
- A null fresh or brackish preset means **Same as salt**. It is stored as
  null, never as a copy of salt's values, so a later change to the salt scale
  carries through.
- One schema rung adds the eight columns. The `diver_migrations.dart`
  backstop gets the same `if (!names.contains(...))` guards as the v144
  columns. There is no data rung and no backfill.
- A dive with no water type (none on the dive and none on its site) uses the
  salt scale. The effective water type is `dive.waterType ?? site.waterType`,
  as `Dive.effectiveWaterType` already defines it.

### Domain

- `VisibilityScales` in `lib/core/domain/visibility/`: holds the salt, fresh
  and brackish `VisibilityScale`, with `forWaterType(WaterType?)`, where null
  maps to salt.
- `AppSettings` gains the eight fields and a `visibilityScales` getter. The
  existing `visibilityScale` getter is **removed**, so every caller has to
  choose a water type (see Anti-goals). The salt preset keeps its existing
  `visibilityScalePreset` field name.
- An invalid or incomplete custom fresh or brackish scale resolves to the
  **salt scale** (the same as Same as salt), not to Tropical as an invalid
  salt custom scale does. Builder's call, made here: a corrupt
  fresh-water setting should degrade to what the diver had before they set
  it.
- `SettingsNotifier.setVisibilityScale` takes a `WaterType` (salt when
  omitted). For fresh and brackish, a null preset clears the preset, and the
  thresholds are kept, as the salt custom thresholds already are, so that
  switching back to Custom restores them.

### Sync and conflicts

- The eight columns join the `diver_settings` sync payload the same way the
  v144 columns did.
- Each gets a `ConflictField` entry in `diver_settings_fields.dart` with a
  localized label (for example "Fresh water visibility scale" and "Fresh
  water visibility scale, excellent from").
- The six new threshold columns join `kUnitlessSettings` in
  `agent_access/data/documents/profile_documents.dart`, next to the v144
  ones.

### Consumers

| Where | Scale used |
| --- | --- |
| Dive details row | the dive's effective water type |
| Dive edit form (chips and caption) | the water type field in the sitting, else the sitting's site's water type |
| Bulk edit | see Bulk edit below |
| Insights visibility chart and drill-down | per row, from `COALESCE(NULLIF(d.water_type,''), NULLIF(s.water_type,''))` |
| Insights Focus factor rows | the same expression, per row |
| Suunto journal fill | the imported dive's effective water type at import (see Suunto journal import) |

- `VisibilityBandSql.whenBranches` takes the water-type SQL expression and
  wraps the existing branches in an outer
  `CASE <wt> WHEN 'fresh' THEN ... WHEN 'brackish' THEN ... ELSE <salt> END`.
  `params` takes `VisibilityScales` and emits the three blocks in that order.
  The chart query (`insights_repository_chart_dives.dart`) gains the
  `LEFT JOIN dive_sites` it lacks today. The Dart twin
  (`VisibilityScale.bandForRange`) is unchanged.
- In the edit form, a band chip picked in a sitting saves the metres of that
  band on the scale active at that moment. If the diver then changes the
  water type in the same sitting, the saved metres stay, and the chip and
  caption re-read them against the new scale. This is the existing rule
  ("a saved range keeps its metres when the diver changes scale") applied
  inside one sitting.

### Bulk edit

Bulk edit can select dives with different water types, and it can set the
water type in the same pass.

- **Precise metres** are written as they are today.
- **A band pick** is resolved **per dive**: each dive gets the range that band
  covers on that dive's own scale. So "Good" on a lake dive and a sea dive
  saves each one's Good range.
- The dive's own scale is read from the dive **as this bulk edit will leave
  it**: the water type the pass sets; else, if the pass clears the water
  type or leaves it alone, the site the pass sets (or the dive's current
  site if the pass leaves the site alone); else salt. A pass that clears the
  site leaves no site to read. This matches the single-dive form, which
  follows the values in the sitting.
- The chip row's caption cannot show one range when the selection mixes
  scales. It shows the band name alone when the selected dives resolve to
  more than one scale (by the rule above), and the range as today when they
  resolve to one.

### Suunto journal import

The journal's visibility band is turned into metres at import time, before
any site or water type is on the dive (the Suunto import sets neither, and
the export carries no salinity). It therefore resolves on the dive's
effective water type at that moment, which is almost always none, so salt.
A site linked later does not re-resolve it. The diver accepted this: it is
what those dives get today, the case is narrow (Suunto journal users diving
fresh water), and the diver can re-pick the band on the dive.

### Settings UI

- The existing "Visibility scale" tile in Settings > Units > Display formats
  stays. Its value reads the salt preset name when fresh and brackish are
  both Same as salt (exactly as today), and "Per water type" otherwise.
- Tapping it opens a new **Visibility scales** page with an intro line and
  three tiles: Salt water, Fresh water, Brackish. Each tile shows its preset
  name, with the band ranges as its subtitle (from
  `visibilityScaleBandLabels`). Tapping a tile opens the existing preset
  picker. For fresh and brackish, the picker lists **Same as salt** first.
  Custom opens the existing custom-threshold dialog, seeded from that water
  type's retained thresholds.
- Every new string goes into all 12 ARB files.

## Left to the builder

- Exact column order and rung number (the next free schema version at merge
  time).
- How the Suunto writer gets the dive's effective water type (a read through
  the fill helper or the dive repository).
- Widget structure of the new settings page, following
  `docs/developer/ui-conventions.md`.
- Test layout, following the existing tests for each touched file.
