# One shared list item for every entity list

Issue: #5542. Release: v1.8.9. Status: approved.

## Intent

Each entity list (dive centers, buddies, trips, dive sites, dives, equipment,
certifications, courses, species) grew its own row widget, one per view mode.
They differ in container, leading shape, title font, metadata colour, trailing
alignment and chevron. The app looks uneven, and every design fix has to be
made up to fifteen times.

The goal is one list item widget in `lib/shared/widgets/` that alone decides
how a row looks. Feature code only says what goes in each slot.

## Goals

- Every entity list row, in detailed and compact mode, is drawn by the shared
  widget.
- One look, as decided below, in every theme preset, light and dark.
- The per-feature `compact_*` and `dense_*` tiles are deleted, and so are the
  detailed tiles that live inside `*_list_content.dart` files. What stays per
  feature is a thin builder that maps the entity onto slots.
- The accidental differences found in the inventory are gone (see "Fixes that
  ride along").

## Non-goals

- Table mode (`ListViewMode.table`) is untouched.
- The list headers (action order, the certifications header wrapping, the
  species header) are a separate issue.
- The untranslated "at" in the German dive date is a separate issue.
- No new settings, and no change to which fields a list shows by default.
- Species grid mode (`SpeciesCard`) is untouched; only the species list rows
  move.

## Anti-goals

- A row that only works for the typical case. Each list is checked with few
  and many items, short and long names, a 6 m reef dive and a 48 m trimix dive
  with badges, at phone and desktop width.
- Losing information a row shows today. Every badge, stat, chip, flag and
  status a row draws today still appears, in the slot that fits it.
- A shared widget riddled with per-feature flags. Something only one list has
  goes in a slot as a widget the feature builds, never as a boolean on the
  shared widget.

## Decisions (made by the maintainer)

1. **Container: flat rows with dividers.** No cards. A row spans the list's
   width, with a hairline divider below it. A selected (open in the detail
   pane) or checked (bulk selection) row takes a container tint.
2. **Leading: a circle for people and icons, a rounded square for logos and
   photos.** Buddy avatars, dive numbers, and site, trip and equipment-type
   icons are circles. Dive center logos, agency logos, equipment cover photos
   and species photos are rounded squares. Both shapes have the same size
   within a mode.
3. **Title: the theme's title role, semibold.** `textTheme.titleMedium` with
   `FontWeight.w600` in detailed mode, so Console shows every title in
   monospace and every other preset keeps its own title face.
4. **Metadata: icon and text in the feature accent.** Stats use
   `resolveFeatureAccent(..., surface: AccentSurface.list)` and fall back to
   `colorScheme.primary` when accents are off, as buddy and site rows do
   today.
5. **Chevron: always shown, hidden in selection mode.** That includes species,
   which has none today. In selection mode a tap checks the row rather than
   opening it, so the chevron goes.
6. **Scope: one PR moves every list.**

## Approaches considered

- **A. One slot widget plus a thin builder per list (chosen).** The shared
  widget owns every visual decision. Each list keeps a small builder that turns
  its entity into slots, so special cases (the dive profile chart, the buddy
  favourite button, the trip upcoming stripe) have a named home. Chosen because
  it fixes the look in one place and still leaves room for what is truly
  per-list.
- **B. A data-driven widget** that reads a list's `EntityCardViewConfig` and
  extracts fields itself. Rejected: dives use a different config system
  (`CardViewConfig`), and the per-list badges (safety finding, unfilled dive,
  closed center, library site) do not fit a field list.
- **C. Shared building blocks only** (a row container, a stat line, an
  avatar) composed freely per list. Rejected: layout could drift again, which
  is the problem the issue describes.

## The widget

`EntityListItem`, in `lib/shared/widgets/entity_list_item/`, split over small
files (the item, its leading, its stat line, its style constants).

### Slots

| Slot | Type | Detailed mode | Compact mode |
| --- | --- | --- | --- |
| `leading` | `EntityListLeading` (shape + child) | 40 px circle or rounded square | 32 px, same shape |
| `title` | `String` | `titleMedium` w600, one line, ellipsis | `titleSmall` w600, one line |
| `titleBadges` | `List<Widget>` | after the title on line 1 (rating, shared, library, closed, flags, unfilled, safety, favourite heart) | same |
| `subtitle` | `Widget?` (usually `LocationWithFlag` or text) | `bodyMedium`, `onSurfaceVariant`, line 2 | `bodySmall`, line 2 |
| `stats` | `List<EntityListStat>` (icon + text) | a wrapping line in the accent colour, line 3 | joined onto line 2 after the subtitle, at most two |
| `statBadges` | `List<Widget>` | right-aligned at the end of the stats line (dive type and mode, site type) | after the stats |
| `trailing` | `Widget?` | top-right block beside the title lines (dive date or profile, rating column, expiry pill, status line, favourite button) | same, height-capped to the two lines |
| `footer` | `List<Widget>` | under the stats: chips (tags, certifications, roles), then the extra-fields grid | not shown |
| `background` | `EntityListBackground?` | full-bleed behind the row: cover photo, map, or a solid attribute colour; text colours from `RecordCardColors.forFill` | same |
| `decoration` | `Widget Function(Widget)?` | wraps the row for the rare list-wide treatment (trip upcoming stripe, closed-center dimming) | same |

### States and behaviour

- `mode`: `ListViewMode.detailed` or `ListViewMode.compact`. A stored `dense`
  value is treated as compact (see "Dense mode").
- `isSelected`, `isChecked` and `isSelectionMode`. In selection mode the
  leading becomes the selection checkbox through the existing
  `SelectionLeading`, and lines below line 1 indent to stay under the text,
  through the existing `SelectionInset`.
- The tint for a selected or checked row is `recordCardSelectionFill(scheme)`,
  one value for both, replacing today's mix of 0.3, 0.5 and none. A highlight
  is not drawn in selection mode, where only the checked tint counts.
- `onTap`, `onDoubleTap`, `onLongPress` and `semanticsLabel`. The row is one
  semantics node: a button carrying the selected state and the label.
- The divider is a 0.5 px `outlineVariant` hairline under each row, full width.
- The chevron is `RecordListChevron` at the mode's size, centred on the row's
  height, hidden when `isSelectionMode`.
- Padding is horizontal `Spacing.s16` in both modes, with vertical
  `Spacing.s12` in detailed and `Spacing.s8` in compact. Values come from
  `lib/core/theme/spacing.dart`; anything off the scale is a named constant in
  the widget's style file.
- Ink: the splash and hover cover the whole row (`InkWell` on a `Material`),
  with no rounded corners.

### Interactive things inside a row

A slot may hold a control that keeps working in selection mode, such as
the buddy favourite button. The widget does not wrap slot content in
`IgnorePointer`; the feature decides.

## Per-list mapping

| List | Leading | Title badges | Subtitle | Stats | Stat badges | Trailing | Footer |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Dive centers | logo, rounded square (store icon in a circle when no logo) | closed tag | location with flag | dive count, price | none | rating | affiliations |
| Buddies | avatar circle with flag badge | none | slot `subtitle` | slots `stat1`, `stat2` | none | favourite button | linked profile, certification, role chips, contact icons, extra fields |
| Trips | trip-type icon circle | country flags, shared | date range, trip subtitle | dives, runtime, nesting note | none | none | none |
| Dive sites | location icon circle | rating, shared, library | slot `subtitle` with flag | slots `stat1`, `stat2` | water type, site types | none | feature types, tags, extra fields |
| Dives | dive number circle (status icon when unfilled) | unfilled, favourite, excluded, safety, rating | location with flag | slots `stat1`, `stat2` | dive type and mode | date slot, mini profile | tags, extra fields |
| Equipment | cover photo rounded square, or type icon circle | none | full name | none | none | type label and status line | assembly, tags, owner chips |
| Equipment sets | folder icon circle | none | description | item count | none | none | none |
| Certifications | agency logo rounded square | none | credentials and issue date | none | none | expiry pill | none |
| Courses | status icon rounded square, tinted by status | none | agency, date, instructor | none | none | status pill | none |
| Species | photo rounded square | none | scientific name, italic | sightings | none | none | none |

Card slot configs keep working exactly as they do now: buddies and sites read
`EntityCardViewConfig`, and dives read `CardViewConfig`. The builder resolves
the slots and hands the shared widget plain values.

Dive rows are reached through `DiveListItem`, which already serves the dive
list, trip pages, site dives, home Recent dives and global search. It keeps
that role and builds an `EntityListItem`.

Global search (`global_search_rows.dart`) uses each list's compact builder, as
it uses the compact tiles today.

Track and GPS track rows (`TrackListCard`, `GpsTrackListTile`,
`NavTrackListRow`) move too, in detailed mode, so the Tracks page matches.

The table above is the complete scope (builder's call). Species means
`SeenSpeciesTile`, the list mode of `species_grouped_view.dart`, drawn in
detailed mode since species has no `ListViewMode`. These stay as they are:

- the species manage page's `SpeciesCatalogTile` and `SpeciesReviewRowTile`,
  which are editing tools rather than browsing lists;
- picker sheets (for example `_EquipmentSetTile`) and other choosers.

### Rows outside a list

Some hosts draw a single row inside their own card rather than in a list:

- `DiveListItem` in the floating card on `trip_day_map_page.dart`;
- `DiveListTile` on `dive_activity_map_page.dart` and `dive_map_content.dart`;
- the certification row inside `course_card.dart`.

The row itself looks the same there. The widget takes `showDivider` (default
true), and these hosts pass false, because their card already bounds the
row. `trip_story_day_page.dart` and `site_dives_section.dart` list several
dives, so they keep the divider. This is a host setting rather than a
per-feature flag (builder's call).

## List-level structure

Group and section headers stay as they are: trip groups in the dive list, site
groups, equipment location and type headings, certification groups, species
category headers, and trip upcoming and past sections. They now sit above
flat rows instead of cards.

Equipment assembly nesting (`AssemblyRowFrame`) keeps its fold toggle. Child
rows indent their leading by one step to show nesting, instead of sitting in
a nested card.

## Dense mode

No list offers dense in its menu any more, and Settings > column config
offers no dense section either. The five `dense_*` tiles (buddy, trip, dive
center, equipment, site) are deleted.

A `dense` value already stored in settings is read as the mode nearest to what
the diver sees today (builder's call):

- the five lists that had a dense tile show compact;
- dives show detailed, as `DiveListItem` already does for `dense`, so no dive
  list changes mode.

This change is presentation-only. `ListViewMode.dense` stays in the enum so
stored values still parse, and the dense card config (`denseCardConfigProvider`,
its repository support and the unreachable dense branch of
`column_config_page.dart`) is left as it is.

The `ListViewMode.table` branch in each content file's tile switch is
unreachable (table mode returns earlier), so it goes with the dense tiles.

## Fixes that ride along

- The compact dive center row's "N dives" is hard-coded English; it uses the
  existing localized dive-count string.
- The certification row's screen-reader label builds "Expired", "Expiring in N
  days" and "issued" in English; it moves to l10n keys.
- The detailed dive center row gains the semantics label the others have.
- `isSelected` meaning "checked" in the compact and dense buddy and site
  tiles disappears with the shared states.
- `CompactDiveListTile`'s hand copy of `RecordListCard` and the luminance
  colours, and `DiveListTile`'s copy of `EntityCardExtraFields`, are removed.
- Compact stats use the accent like detailed ones (today compact buddy and
  site use `onSurfaceVariant`, and compact trips use `primary`).

## Constraints

- Colours, type, spacing and radii come from `docs/developer/ui-conventions.md`
  APIs. `lib/shared/widgets/` is guarded by `spacing_literals_test.dart`.
- Contrast: text 4.5:1 and graphics 3:1 on every preset, including on a
  background (photo, map, attribute colour) via `RecordCardColors.forFill`.
- `test/shared/widgets/record_list_chevron_adoption_test.dart` and the other
  architecture guards must still hold. Change a guard only where the new
  widget replaces what it pinned.
- Tests run in one isolate in CI; any test that replaces global state restores
  it.
- Files stay under 800 lines; the large content files must not grow.
- Units follow the active diver's settings through `unitFormatterProvider`.

## Left to the builder

- The exact private sizes inside the widget (the leading's font size, the
  badge gap), within the scales.
- How each feature's builder is named and where it lives (one file per
  feature, beside its list content).
- Which existing tests move to the shared widget's own test file, and which
  stay as per-list tests of slot content.
- The order of migration inside the PR.
