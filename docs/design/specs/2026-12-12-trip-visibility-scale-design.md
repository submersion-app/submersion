# A trip's own visibility scale (issue #5543)

## Intent

A diver's visibility scales are set once (one each for salt, fresh and
brackish water since #5489). That fits a diver who always dives in the same
kind of water and fails the common case of diving at home in one kind of
water and travelling to another. A diver whose salt scale is Cold water
taps "Good" on a Red Sea dive and the app saves 6-12 m, which is a poor day
there. The only workaround today is flipping the global setting before the
trip and back after it, which is easy to forget and mislabels every dive
logged in between.

Tapping a visibility chip saves metres, not the word, so a dive rated on the
wrong scale keeps the wrong metres. The scale that is active when a chip is
tapped is the one that matters most.

Success: the diver's profile stays on Cold water, the Red Sea trip is set to
Tropical, and tapping "Good" on a Red Sea dive saves 15-30 m. The dive form
says which scale is in use and why.

## Goals

- A trip can carry an optional visibility scale: Tropical, Temperate, Cold
  water, or Custom with the trip's own three thresholds. Unset means "Use my
  default", the diver's own scales.
- Every dive on that trip reads on the trip's scale for everything
  visibility-related: turning a chip into a range on save, choosing the
  selected chip for a stored range, the caption and labels for a measured
  distance or range (dive form, dive detail), bulk edit, the Suunto journal
  import, and Insights.
- Dives without a trip keep the diver's per-water-type scales, as today.
- The dive form names the scale in use and where it comes from.
- Changing a trip's scale offers to re-rate the trip's dives whose stored
  range is exactly a chip on the scale they were read on before.
- The new trip fields sync, back up (UDDF), export (CSV/Excel) and appear in
  sync conflict resolution like other trip fields.

## Non-goals

- A per-dive scale override (the issue's "possible follow-up"). Not built
  here.
- Per-water-type scales on a trip. Decided: one trip scale replaces all three
  of the diver's water-type scales (see Decisions).
- Re-rating dives when a dive moves into or out of a trip, when a trip is
  created from a selection, or when the diver's own scales change. Stored
  metres stay; only labels follow (as the issue states for moving a dive).
- The PDF logbook templates: they print visibility with
  `formatDiveVisibilityPlain`, which takes no scale, so nothing changes there.

## Anti-goals

- Silently rewriting stored metres. A re-rate only ever happens after the
  diver confirms it, and only for ranges that exactly match a chip.
- Insights and the dive form disagreeing about a dive's band.
- A broken custom trip scale producing unreachable bands. It falls back.

## Decisions (made with the maintainer)

1. **A trip scale replaces all three water-type scales.** Every dive on the
   trip reads one scale whatever its water type. Simple to explain ("Tropical
   scale (from trip)"); fits a mixed cenote-and-reef trip and a lake or
   springs trip.
2. **Changing a trip's scale offers to re-apply it** to existing dives whose
   range exactly matches a chip on the old scale (see Re-rate below).
3. **A trip can hold Custom with its own thresholds**, edited on the trip.
4. **Storage mirrors diver settings** (approach A below).
5. **A side trip inherits its parent's scale** when it has none of its own
   (side trips, issue #3658). A side trip that sets a scale uses its own.
   "Parent" means a valid parent under the side-trip rule
   (`side_trip_sql.dart` and `side_trips.dart`): a stored link to a missing
   trip, a parent that is itself a side trip, or a self-link counts as no
   parent.
6. **A shared trip's scale covers every profile's dives on it** (shared
   trips, issue #2594): the scale belongs to the place. The re-rate prompt
   offers only the active profile's own dives, never another diver's stored
   metres. Who may edit the trip's scale follows whatever already governs
   editing the trip's other fields.

## Approaches considered

- **A. Store the choice like diver settings (chosen).** Nullable
  `visibility_scale` text on `trips` (`tropical`, `temperate`, `coldWater`,
  `custom`) plus three nullable custom threshold reals. Dart resolves it with
  `VisibilityScale.forPreset`, so preset values live in one place; the SQL
  reads preset thresholds through a `CASE` generated from the Dart constants.
  Chosen because it reuses the settings resolver and fallback rule and keeps
  preset numbers defined only in Dart.
- **B. Store the preset name plus resolved thresholds always.** Simpler SQL,
  and a trip keeps its numbers if a preset is retuned, but preset values
  would live in two places and the pattern differs from diver settings.
- **C. A separate trip-scales table.** Built for per-water-type trip scales,
  which decision 1 rules out.

## Design

### Data model

`trips` gains four nullable columns (new schema rung, next after the current
`currentSchemaVersion`; table definition in
`lib/core/database/tables/trip_tables.dart`, rung under
`lib/core/database/migrations/`, never in `database.dart`):

| Column | Type | Meaning |
| --- | --- | --- |
| `visibility_scale` | text, null | `tropical`, `temperate`, `coldWater`, `custom`; null is "Use my default" |
| `visibility_excellent_m` | real, null | Custom only: excellent at or above |
| `visibility_good_m` | real, null | Custom only: good at or above |
| `visibility_moderate_m` | real, null | Custom only: moderate at or above |

The custom columns are kept when the preset moves off Custom (as diver
settings keep theirs), so switching back restores them. No backfill: every
existing trip reads null, which is today's behaviour.

`Trip` gains `visibilityScalePreset` (`VisibilityScalePreset?`) and the three
custom values, with `copyWith`, equality and the row mapper
(`trip_row_mapper.dart`). An unknown stored preset string (a newer peer)
reads as null.

### The resolution rule

One pure function decides a dive's scale, used by every Dart reader:

```
VisibilityScale effectiveVisibilityScale({
  required VisibilityScales diverScales,
  required WaterType? waterType,   // dive's own, else its site's
  required VisibilityScale? tripScale, // the trip's, else its valid parent's
})
```

The trip half is resolved first: the dive's trip's own usable scale, else
its valid parent's usable scale, else null. Callers that hold a `Trip` get
the parent through the existing side-trip helpers; a small
`tripVisibilityScale(trip, parent)` helper keeps this in one place.

- Trip scale (own, else parent's) present: that scale. Presets resolve to the
  preset constants. Custom with all three thresholds present and valid
  resolves to them; Custom missing or invalid falls back to the diver's scale
  for the dive's water type (the rule `VisibilityScales.resolveOverride`
  already follows: a broken override degrades to what the diver had).
- Otherwise `diverScales.forWaterType(waterType)`, as today.

A trip helper (`Trip.visibilityScale` getter returning `VisibilityScale?`,
null for unset or broken custom) keeps the Trip-side half in one place.

### SQL (Insights)

`VisibilityBandSql` gets a trip branch ahead of the water-type branches. The
callers (`insights_repository_focus.dart`,
`insights_repository_chart_dives.dart`, and the distribution query in
`insights_repository.dart`) LEFT JOIN `trips` on the dive's `trip_id`, and
LEFT JOIN the trip's valid parent with the same validity rule as
`side_trip_sql.dart` (parent exists, has no parent of its own, is not the
trip itself). The trip branch is emitted twice, own trip first, then parent,
each with its own guard, ahead of the water-type branches.

- Each threshold is an SQL expression over the trip row:
  `CASE t.visibility_scale WHEN 'tropical' THEN 30 WHEN 'temperate' THEN 20
  WHEN 'coldWater' THEN 12 WHEN 'custom' THEN t.visibility_excellent_m END`,
  generated from `VisibilityScale.tropical` and friends so the numbers cannot
  drift from Dart.
- The trip branch's guard is "the trip has a usable scale": a known preset,
  or custom with all three thresholds present and strictly descending and
  positive (the SQL twin of `isValid`). A trip failing the guard falls
  through to the water-type branches, matching the Dart fallback.
- The branch bodies are the same measured and range CASE shapes as today,
  with threshold expressions in place of `?` placeholders. Refactor
  `_branches` to take threshold expressions so the shape stays shared.

### Every Dart reader needs the parent

Wherever a reader holds a dive's trip (the dive form session, the dive
detail's hydrated `dive.trip`, bulk edit's selection read, the Suunto
writer), it also needs that trip's valid parent's scale when the trip has
none. Load it through the existing side-trip helpers (a provider keyed by
trip id for widgets, a joined read for repositories) rather than adding a
second definition of "valid parent".

### Dive form (unified editor)

`dive_visibility_row.dart` already reads the sitting's water type and site.
It also reads `diveTripField` from the session, so picking a different trip
in the same sitting changes the chips' meaning immediately.

The row shows a source line naming the active scale:

- "Tropical scale (from trip)" when the trip supplies it.
- "Cold water scale" when the diver's own scale applies (with no source
  suffix, or "(your salt water scale)" when the diver's scales are not
  uniform; builder's wording call, see Left to the builder).

A stored range that matches no chip on the active scale keeps showing as the
caption, as today.

### Dive detail

`dive_detail_details_section.dart` resolves through the same function using
`dive.trip` (hydrated on the dive entity) instead of
`forWaterType(dive.effectiveWaterType)` alone.

### Bulk edit

`bulkVisibilityScale` and `BulkDiveEditService._applyVisibilityBand` resolve
each dive's scale with the trip rule. The selection read
(`readDiveWaterTypes`) also reads each dive's trip scale, and a Trip row set
in the same bulk edit counts the way a Site row already does
(`waterTypeAfterBulkEdit`): the scale a dive reads after the edit is the new
trip's, else the diver's for its water type after the edit.

### Suunto journal import

`suunto_journal_writer.dart` resolves the scale for the dive it fills,
including its trip, before `scale.rangeFor(band)`.

### Trip editing

The trip's scale is edited on a trip overview card editor
(`trip_overview_card_editors.dart` and `trip_edit_fields.dart`), with the
fields on `TripField` and the trip edit save path. The picker offers
"Use my default", Tropical, Temperate, Cold water and Custom; Custom reveals
the three threshold fields with the same validation as Settings (strictly
descending, positive), in the diver's depth unit. Reuse the Settings
visibility scale picker's pieces where they fit. The trip overview shows the
chosen scale when one is set.

### Re-rate (offer to re-apply)

When a trip save changes the trip's effective scale (preset change, custom
threshold change, or setting/clearing it):

1. The dives in scope are the active profile's own dives on the trip and on
   its valid side trips that have no scale of their own (they inherit the
   change). Another profile's dives on a shared trip are never offered. For
   each in-scope dive with a stored range and no measured distance: `old` is
   the scale it read on before the save (the old trip scale, else the active
   diver's scale for its water type), `new` the scale after.
   `band = old.bandMatching(range)`.
   If `band` is non-null and `new.rangeFor(band) != range`, it is a candidate.
2. No candidates: nothing is shown.
3. Candidates: after the save, a dialog lists the moves grouped by band, for
   example "Good: 6-12 m becomes 15-30 m (3 dives)", with "Re-rate dives" and
   "Keep as logged". Metres shown in the diver's depth unit.
4. "Re-rate dives" writes the new ranges through the dive repository's normal
   update path, so each dive gets a fresh HLC and syncs as an ordinary edit.
   No migration rung rewrites data.

Dives with a measured distance, ranges that match no chip (typed or spanning
two bands), and dives whose band maps to the same range on both scales are
left alone.

### Sync, backup, export

- **Sync:** trips sync as whole rows, so the new columns travel with them.
  Add the four fields to the sync conflict catalogue
  (`site_trip_fields.dart`) with labels and an enum labeler for the preset.
- **UDDF:** export the preset and custom thresholds in the trip's extension
  element (`uddf_export_builders.dart`) and read them back
  (`uddf_import_parsers.dart`, `uddf_entity_importer.dart`), omitting them
  when unset as other optional trip fields are.
- **CSV/Excel:** add the scale to the trip export (`csv_export_service.dart`)
  and its Excel twin, as a readable preset name plus thresholds for custom.
- **Agent access:** include the scale in trip documents and writes
  (`trip_documents.dart`, `trip_writes.dart`) alongside other trip fields.

### Localization

New strings (trip field label, "Use my default", source line, re-rate dialog)
go in `app_en.arb` and every locale file, following the project's l10n flow.

## Left to the builder

- Exact copy for the source line when the diver's own scale applies.
- Which overview card hosts the setting (whichever holds comparable trip-wide
  settings).
- Whether the re-rate prompt appears from the trip save flow directly or
  from a post-save hook in the trip editing host, as long as it shows only
  after a successful save.
- Test layout and helper file names.

## Testing

- Unit: `effectiveVisibilityScale` (no trip, trip preset, trip custom valid,
  trip custom invalid falls back per water type, unknown preset string,
  side trip inheriting its parent, side trip with its own scale, an invalid
  parent link read as no parent).
- Shared trip: another profile's dive on the trip reads the trip's scale,
  and the re-rate candidates exclude it.
- SQL: Insights distribution and Focus rows put a trip dive in the trip
  scale's band and a no-trip dive in its water-type band; an invalid custom
  trip falls back; a SQL-versus-Dart parity test over sample ranges.
- Migration: the rung adds the columns, existing trips read null.
- Widget: the dive form chips and source line follow a trip picked in the
  same sitting; the dive detail label uses the trip scale.
- Bulk edit: a selection across a Tropical trip and a no-trip Cold water dive
  claims no single scale; a Trip row set in the edit changes it.
- Re-rate: candidate selection (chip match, typed range, measured distance,
  same range on both scales), the dialog only when candidates exist, and the
  write path.
- UDDF and CSV round trip of the new fields.
- Range of divers: a trip with 0 dives, with 1, and with hundreds (the
  re-rate dialog groups by band, so its size does not grow with dive count).
