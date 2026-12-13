# Shared Entity List Item Implementation Plan

> **Superseded.** This plan built the flat-row design that the revised spec
> (`docs/design/specs/2026-12-12-shared-entity-list-item-design.md`) drops.
> It was executed, then rejected on sight in favour of keeping the
> production cards; the branch now frames every list's existing content with
> `EntityListItem` instead. Kept as the record of what was tried.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans
> to implement this plan task-by-task, inline in this session. Steps use
> checkbox (`- [ ]`) syntax for tracking.

**Goal:** Draw every entity list row, in detailed and compact mode, with one
shared flat-row widget, and delete the per-feature tiles.

**Architecture:** `EntityListItem` in `lib/shared/widgets/entity_list_item/`
owns every visual decision: padding, divider, tint, text roles, accent stat
colour, leading shape and size, chevron, selection checkbox and semantics.
Each feature keeps one thin builder file that maps its entity onto the
widget's slots. Lists migrate one per task; each task deletes the tiles it
replaces and moves their tests onto the builder.

**Tech Stack:** Flutter, Riverpod (`ConsumerWidget`), flutter_test.

**Spec:** `docs/design/specs/2026-12-12-shared-entity-list-item-design.md`

## Global Constraints

- Colours, type, spacing and radii come from the APIs in
  `docs/developer/ui-conventions.md`: `colorScheme` roles, `textTheme` roles,
  `Spacing.sN`, `Radii.rN`. No colour literals. `lib/shared/widgets/` is
  guarded by `test/architecture/spacing_literals_test.dart`.
- The shared widget takes pre-localized strings only and imports no l10n, so
  consumer tests need no localization delegates.
- New l10n keys go in every ARB under `lib/l10n/arb/`, in the feature's own
  group, with real translations; Arabic plurals carry zero, one, two, few,
  many and other.
- Units come from `unitFormatterProvider`.
- A test that replaces global state restores it in `addTearDown`.
- Files stay under 800 lines. Content files must not grow; each migration
  should shrink its content file.
- Run only the test files a task writes or changes, by path. Never a folder.
- `dart format .` and `flutter analyze` pass before each commit.
- Stage explicit paths, never a directory. No throwaway screenshot file is
  ever committed.

## Look (values from the spec)

| Property | Detailed | Compact |
| --- | --- | --- |
| Row padding | horizontal `Spacing.s16`, vertical `Spacing.s12` | horizontal `Spacing.s16`, vertical `Spacing.s8` |
| Leading box | 40 | 32 |
| Leading shape | circle, or rounded square with `Radii.r8` | same |
| Title | `titleMedium` w600, 1 line, ellipsis | `titleSmall` w600, 1 line, ellipsis |
| Subtitle | `bodyMedium`, secondary text colour | `bodySmall`, secondary text colour |
| Stats | `bodySmall`, accent colour, icon size 14, gap `Spacing.s12`, wrap | at most two, on line 2 after the subtitle |
| Footer | shown under the stats, gap `Spacing.s6` | not shown |
| Chevron | `RecordListChevron.detailedSize` | `RecordListChevron.compactSize` |
| Divider | 0.5 px `outlineVariant`, full width, under the row | same |
| Tint | `recordCardSelectionFill(scheme)` when selected (outside selection mode) or checked | same |

Text colours: with no `fill`, primary text is `onSurface`, secondary is
`onSurfaceVariant`, and accent is
`resolveFeatureAccent(context, ref, surface: AccentSurface.list, featureId:)`
falling back to `colorScheme.primary`. With a `fill` (or while tinted),
colours come from `RecordCardColors.forFill(scheme, fill)`.

## Review Focus

1. A very long title (a 60-character site name) beside three title badges
   and a trailing block: the title ellipsises and nothing overflows at 320
   px wide. Test in Task 1.
2. Selection mode on a row whose trailing slot holds a live control (the
   buddy favourite button): the control still toggles and the row tap
   checks the row. Test in Task 4.
3. A row with a photo or map background and selection: the background goes
   while the row is tinted, and text stays at the contrast the fill gives.
   Test in Task 2 (widget) and Task 6 (dives).
4. A stored `dense` mode: buddies, sites, trips, centers and equipment show
   compact rows; dives show detailed. Test in Task 11.
5. Text scale 2.0 in compact mode: line 2 wraps or ellipsises without a
   RenderFlex overflow. Test in Task 1.

---

## Task 0: Before screenshots (throwaway, never committed)

**Files:**
- Create (scratchpad only):
  `/private/tmp/claude-501/s/269290005482/scratchpad/shots/list_shots_test.dart`

Capture HEAD's rows with a headless golden harness, the route recorded in
memory (`widget-screenshot-via-throwaway-golden`): load Roboto and
MaterialIcons from the Flutter SDK cache in `setUpAll`, render the app's real
theme through `AppThemeRegistry.resolveTheme`, and set `tester.view`
physical size with `addTearDown(tester.view.reset)`.

- [ ] **Step 1:** Write the harness. For each list it pumps the list content
  widget with provider overrides holding a small realistic fixture (three to
  five rows: a long name, a short one, a checked row in selection mode, and
  for dives a 6 m reef dive and a 48 m trimix CCR dive). Captures:
  - every list in detailed and compact, light, phone width (390 x 844);
  - dives and sites in dark, and at desktop master-pane width (440 wide);
  - buddies in the Console preset (shows the monospace title mismatch).
- [ ] **Step 2:** Copy the harness to `test/zz_shots/list_shots_test.dart`,
  run `flutter test test/zz_shots/list_shots_test.dart --update-goldens`,
  copy the PNGs to the scratchpad as `<nn>-<screen>-before[-dark][-phone].png`,
  then `rm -rf test/zz_shots`. Check `git status` shows nothing under `test/`.

## Task 1: The shared widget

**Files:**
- Create: `lib/shared/widgets/entity_list_item/entity_list_item.dart`
- Create: `lib/shared/widgets/entity_list_item/entity_list_leading.dart`
- Create: `lib/shared/widgets/entity_list_item/entity_list_stat.dart`
- Create: `lib/shared/widgets/entity_list_item/entity_list_item_colors.dart`
- Create: `lib/shared/widgets/entity_list_item/entity_list_item_style.dart`
- Test: `test/shared/widgets/entity_list_item/entity_list_item_test.dart`

**Interfaces (produces):**

```dart
enum EntityListLeadingShape { circle, roundedSquare }

class EntityListLeading {
  const EntityListLeading({
    required this.child,
    this.shape = EntityListLeadingShape.circle,
    this.fill, // null: accent at 0.15 alpha, else primaryContainer
  });
  // Also: EntityListLeading.image(ImageProvider, {shape = roundedSquare})
}

class EntityListStat {
  const EntityListStat({required this.icon, required this.text, this.tooltip});
  final IconData icon;
  final String text;
  final String? tooltip;
}

/// Colours for slot content, published by the row so feature slot widgets
/// (LocationWithFlag, chips) can match title, subtitle and accent.
class EntityListItemColors extends InheritedWidget {
  final Color primaryText, secondaryText, accent;
  static EntityListItemColors of(BuildContext context);
}

abstract final class EntityListItemStyle {
  static const double detailedLeadingSize = 40;
  static const double compactLeadingSize = 32;
  static const double dividerThickness = 0.5;
  static const int compactMaxStats = 2;
}

class EntityListItem extends ConsumerWidget {
  const EntityListItem({
    super.key,
    required this.featureId,
    required this.title,
    this.mode = ListViewMode.detailed, // dense and table draw as compact
    this.leading,
    this.titleBadges = const [],
    this.subtitle,
    this.stats = const [],
    this.statBadges = const [],
    this.trailing,
    this.footer = const [],
    this.background, // Widget Function(BuildContext, Widget content)?
    this.fill,
    this.decoration, // Widget Function(Widget row)?
    this.isSelected = false,
    this.isChecked = false,
    this.isSelectionMode = false,
    this.isSelectable = true,
    this.onCheckedChanged, // ValueChanged<bool>?
    this.onTap,
    this.onDoubleTap,
    this.onLongPress,
    this.semanticsLabel,
    this.showDivider = true,
  });
}
```

Layout: a `Row` of leading (wrapped in `SelectionLeading`, top-aligned), a
text `Column` (line 1: title + badges + trailing; then subtitle; then stats +
stat badges; then footer), and `RecordListChevronRow`'s chevron centred on
the whole height, hidden when `isSelectionMode`. With no `leading`, the row
uses `SelectionCheckboxSlot` so the checkbox still appears. In compact mode,
line 2 is subtitle, then up to `compactMaxStats` stats, then stat badges, in
one ellipsising row. Background order, bottom to top: tint or `fill` (a
`Material` the `InkWell` paints on), `background` (skipped while tinted),
content. The whole row is one `Semantics(container: true, button: true,
selected: isSelected && !isSelectionMode, checked: isSelectionMode ? isChecked
: null, label: semanticsLabel)`.

- [ ] **Step 1: Write the failing tests** in
  `test/shared/widgets/entity_list_item/entity_list_item_test.dart`, pumping
  under a `ProviderScope` with `accentListIconsProvider` overridden:
  - `'title uses titleMedium w600 in detailed and titleSmall w600 in compact'`:
    read the post-merge style with
    `tester.renderObject<RenderParagraph>(find.text('Blue Corner')).text.style`
    and compare `fontSize`, `fontWeight` and `fontFamily` with
    `Theme.of(context).textTheme.titleMedium` / `titleSmall`, under a theme
    that gives title roles a different family from body roles (as Console does).
  - `'draws no Card and a 0.5 px outlineVariant divider'`:
    `find.byType(Card)` finds nothing; the divider `BoxDecoration` border bottom
    has width 0.5 and colour `scheme.outlineVariant`.
  - `'showDivider false draws no divider'`.
  - `'selected row is tinted with recordCardSelectionFill'`, and
    `'checked row in selection mode takes the same tint'`, and
    `'selected row in selection mode is not tinted'`.
  - `'chevron shows outside selection mode and hides inside it'`:
    `find.byType(RecordListChevron)` findsOne, then findsNothing.
  - `'leading circle is 40 in detailed and 32 in compact'` and
    `'rounded square leading clips with Radii.r8'`.
  - `'stats use the feature accent, or primary when accents are off'`: the
    stat text's `RenderParagraph` colour equals the accent from
    `FeatureAccentColors`, then `scheme.primary` with the override false.
  - `'compact shows at most two stats and no footer'`.
  - `'a long title ellipsises beside badges and trailing at 320 wide'`:
    `tester.takeException()` is null and the title paragraph
    `didExceedMaxLines` is true.
  - `'compact at text scale 2.0 does not overflow'`.
  - `'one semantics node: button, label, selected'`: `tester.getSemantics`
    matches `isButton: true, label: 'Anna Berg', isSelected: true`.
  - `'tap, double tap and long press reach their callbacks'`.
  - `'a fill sets text colours from RecordCardColors.forFill'`.
- [ ] **Step 2:** Run
  `flutter test test/shared/widgets/entity_list_item/entity_list_item_test.dart`;
  expect failures because `EntityListItem` is undefined.
- [ ] **Step 3:** Implement the five files to the interface above and the
  Look table.
- [ ] **Step 4:** Run the test file; expect all pass. Run
  `flutter test test/architecture/spacing_literals_test.dart`.
- [ ] **Step 5:** Commit `feat(shared-widgets): add the shared entity list item`.

## Task 2: Backgrounds and decoration

**Files:**
- Modify: `lib/shared/widgets/entity_list_item/entity_list_item.dart`
- Test: `test/shared/widgets/entity_list_item/entity_list_item_background_test.dart`

- [ ] **Step 1: Write the failing tests:**
  - `'background wraps the content full-bleed with no rounded clip'`: the
    background widget's rect equals the row's rect.
  - `'background is dropped while the row is tinted'`.
  - `'text over a dark fill is white, over a light fill black87'`
    (`RecordCardColors` values).
  - `'decoration wraps the whole row including the divider'`.
  - `'ink splash covers the row with a rectangular shape'`: the `InkWell`
    has no `borderRadius` and no `customBorder`.
- [ ] **Step 2:** Run the file; expect failures.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the file and Task 1's file; expect all pass.
- [ ] **Step 5:** Commit `feat(shared-widgets): backgrounds on the shared list item`.

## Task 3: Dive centers

**Files:**
- Create: `lib/features/dive_centers/presentation/widgets/dive_center_list_item.dart`
  (`DiveCenterListItem` ConsumerWidget: `entry`, `mode`, `isSelected`,
  `isChecked`, `isSelectionMode`, `onTap`, `onCheckedChanged`)
- Modify: `lib/features/dive_centers/presentation/widgets/dive_center_list_content.dart`
  (the tile switch at about line 749 becomes one `DiveCenterListItem`)
- Delete: `dive_center_list_tile.dart`, `compact_dive_center_list_tile.dart`
  (the dense tile goes in Task 11)
- Modify: `lib/features/global_search/presentation/widgets/global_search_rows.dart`
- Tests: create `test/features/dive_centers/presentation/widgets/dive_center_list_item_test.dart`;
  update `dive_center_list_content_test.dart`, `dive_center_country_flags_test.dart`,
  `dive_center_logo_surfaces_test.dart`, `closed_dive_center_tiles_test.dart`,
  `dive_center_list_price_test.dart`; delete `compact_dive_center_list_tile_test.dart`
  after moving its cases; update `test/features/global_search/presentation/global_search_rows_test.dart`.

Slots: leading is the logo as a rounded square
(`EntityListLeading.image`), or the store icon in a circle when there is no
logo; title badges hold the closed tag; subtitle is
`LocationWithFlag(FlagSection.diveCenters)`; stats are the dive count
(`l10n.diveCenters_label_diveCount`) and the single-dive price; trailing is the
star rating; footer is the affiliations; closed centers take
`decoration` with `Opacity(0.6)` (today's `greyIfClosed`).

- [ ] **Step 1: Write the failing tests** in `dive_center_list_item_test.dart`:
  - `'logo draws as a rounded square, no logo as a store icon circle'`.
  - `'compact dive count is localized'`: with the German delegate, the row
    shows the German plural, not `'3 dives'`.
  - `'has a semantics label with the center name'`.
  - `'closed center is dimmed and tagged'`.
  - `'detailed and compact both render through EntityListItem'`.
- [ ] **Step 2:** Run it; expect failures.
- [ ] **Step 3:** Implement the builder, wire the content file and global
  search, delete the two tiles, and port the deleted tiles' tests.
- [ ] **Step 4:** Run every test file listed above by path; expect all pass.
- [ ] **Step 5:** Commit `feat(dive-centers): draw dive center rows with the shared list item`.

## Task 4: Buddies

**Files:**
- Create: `lib/features/buddies/presentation/widgets/buddy_list_item.dart`
  (`BuddyListItem`; keeps `_AvatarFlagBadge` and `_BuddyChip` as private
  widgets, moved here)
- Modify: `buddy_list_content.dart` (switch at about line 985),
  `global_search_rows.dart`
- Delete: `buddy_list_tile.dart`, `compact_buddy_list_tile.dart`
- Tests: create `buddy_list_item_test.dart`; port `buddy_list_tile_test.dart`,
  `buddy_list_tile_country_test.dart`, `buddy_list_tile_profile_chip_test.dart`,
  `compact_buddy_list_tile_test.dart` into it and delete them; update
  `buddy_list_content_test.dart` and `test/core/theme/theme_preset_accents_test.dart`.

Slots: leading is the `ProfileAvatar` circle with the flag badge; subtitle,
stat1 and stat2 come from `buddyDetailedCardConfigProvider` or
`buddyCompactCardConfigProvider` by mode, through `resolveCardSlot` and
`BuddyFieldAdapter` as today; trailing is `BuddyFavoriteButton`; footer is
the chip wrap then `EntityCardExtraFields`. The semantics label keeps today's
country rule.

- [ ] **Step 1: Write the failing tests:**
  - `'favourite button toggles in selection mode while a row tap checks the row'`
    (Review Focus 2).
  - `'slot config drives subtitle and stats in both modes'`.
  - `'semantics label names the country when only the flag shows it'`.
  - `'compact stats use the accent'`.
- [ ] **Step 2:** Run; expect failures.
- [ ] **Step 3:** Implement, wire, delete, port tests.
- [ ] **Step 4:** Run the listed files; expect all pass.
- [ ] **Step 5:** Commit `feat(buddies): draw buddy rows with the shared list item`.

## Task 5: Trips

**Files:**
- Create: `lib/features/trips/presentation/widgets/trip_list_item.dart`
- Modify: `trip_list_content.dart` (remove `TripListTile` at about lines
  1108-1342; switch at about line 938), `global_search_rows.dart`, and
  `TripSearchDelegate` rows in the same file
- Delete: `compact_trip_list_tile.dart`
- Tests: create `trip_list_item_test.dart`; update `trip_list_content_test.dart`,
  `trip_list_tile_layout_test.dart`, `trip_list_tile_semantics_test.dart`,
  `trip_country_flags_placement_test.dart`, `trip_tile_date_format_test.dart`;
  port and delete `compact_trip_list_tile_test.dart`.

Slots: leading is the sailing or flight icon circle; title badges are
`TripCountryFlags` (max 3 in compact) and the shared icon; subtitle is the
date range then the trip subtitle; stats are dives, runtime and the nesting
note; background is the cover photo through `DiveCardPhotoBackground`, with
`fill: DiveCardPhotoScrim.textBase(brightness)`; decoration is
`UpcomingTripStripe(show: isUpcoming, onFill: isTinted)`. Side trips keep
`SideTripIndent` in the content file. The trip name is no longer repeated
under the date.

- [ ] **Step 1: Write the failing tests:** `'flags follow the title as badges'`,
  `'upcoming trip keeps its stripe and the stripe uses primary when tinted'`,
  `'cover photo is full-bleed and dropped when checked'`,
  `'trip name appears once'`.
- [ ] **Step 2:** Run; expect failures.
- [ ] **Step 3:** Implement, wire, delete, port tests.
- [ ] **Step 4:** Run the listed files; expect all pass.
- [ ] **Step 5:** Commit `feat(trips): draw trip rows with the shared list item`.

## Task 6: Dive sites

**Files:**
- Create: `lib/features/dive_sites/presentation/widgets/site_list_item.dart`
  (`SiteListItem`; the map background moves to a private
  `_SiteMapBackground` in `site_list_item_map_background.dart` to keep both
  files under 400 lines)
- Modify: `site_list_content.dart` (switch at about line 1727),
  `global_search_rows.dart`, `site_dives_section.dart` if it draws site rows
- Delete: `site_list_tile.dart`, `compact_site_list_tile.dart`
- Tests: create `site_list_item_test.dart`; port `site_list_tile_test.dart` and
  `compact_site_list_tile_test.dart`, then delete them; update
  `site_list_content_test.dart`, `site_list_content_grouped_test.dart`,
  `site_list_content_restore_test.dart`, `site_list_keyboard_navigation_test.dart`,
  `test/features/osm_tile_user_agent_test.dart`.

Slots: leading is the `location_on` circle; title badges are rating, shared,
`LibrarySiteBadge`; subtitle is `LocationWithFlag(FlagSection.sites)` from the
subtitle slot; stats from slots stat1 and stat2; stat badges are the water
type and `DiveTypeBadgeRow`; footer is feature chips, up to three `TagChip`s
plus "+N", then `EntityCardExtraFields`; background is the cover photo or the
map (when `showMapBackgroundOnSiteCardsProvider`), never while tinted.

- [ ] **Step 1: Write the failing tests:** `'map background shows untinted and goes when selected'`
  (Review Focus 3), `'a 60-character site name ellipsises on one line'`,
  `'water type and site types sit at the end of the stats line'`,
  `'semantics label includes the dive count'`.
- [ ] **Step 2:** Run; expect failures.
- [ ] **Step 3:** Implement, wire, delete, port tests.
- [ ] **Step 4:** Run the listed files; expect all pass.
- [ ] **Step 5:** Commit `feat(dive-sites): draw site rows with the shared list item`.

## Task 7: Dives

**Files:**
- Create: `lib/features/dive_log/presentation/widgets/dive_list_row.dart`
  (`DiveListRow`: the slot builder for both modes, from `DiveSummary` and an
  optional full `Dive`)
- Create: `lib/features/dive_log/presentation/widgets/dive_list_row_slots.dart`
  if `DiveListRow` passes 400 lines (title badges, trailing date and
  profile, extra-field footer)
- Modify: `dive_list_item.dart` (builds `DiveListRow`; `dense` and `table`
  map to detailed as today), `dive_list_page.dart` (remove `DiveListTile`,
  about lines 499-1255), `dive_list_content.dart`,
  `dive_activity_map_page.dart`, `dive_map_content.dart`,
  `trip_day_map_page.dart` (`showDivider: false` in the floating card)
- Delete: `compact_dive_list_tile.dart`
- Tests: create `dive_list_row_test.dart`; port `compact_dive_list_tile_test.dart`
  and delete it; update the `dive_list_tile_*` page tests,
  `dive_list_content_test.dart`, `dive_tile_chevron_alignment_test.dart`,
  `dive_tile_highlight_fill_test.dart`, `dive_tile_tap_ink_test.dart`,
  `dive_list_tile_type_badges_test.dart`, `dive_list_country_flags_test.dart`,
  and the home Recent dives test.

Slots: leading is the `#N` circle (status icon when unfilled); title from
the title slot of `detailedCardConfigProvider` / `compactCardConfigProvider`;
title badges are `UnfilledDiveChip`, favourite heart, excluded icon,
`SafetyFindingBadge`, rating; subtitle is `LocationWithFlag(FlagSection.dives)`;
trailing is the date slot over the mini profile (detailed) or the date
(compact); stats from stat1 and stat2 through `DiveCardStat` text; stat
badges are dive type and `DiveModeBadge`; footer is `TagChips` (max 3, when
`showTags`) then `EntityCardExtraFields`-style grid built from the dive's
extra fields (the inline copy in `DiveListTile` is removed); background is
photo or map as today; `fill` is the attribute colour from
`cardColorAttributeProvider`. The `ValueKey('dive_row_highlight')` marker
stays inside the row for the existing tests.

- [ ] **Step 1: Write the failing tests:** `'48 m trimix CCR dive shows mode and type badges without overflow at 390 wide'`,
  `'6 m reef dive with no tags draws no footer'`,
  `'attribute colour fills the row and sets text colour'`,
  `'floating map card row has no divider'`,
  `'stored dense draws detailed'`.
- [ ] **Step 2:** Run; expect failures.
- [ ] **Step 3:** Implement, wire every host, delete, port tests.
- [ ] **Step 4:** Run the listed files; expect all pass.
- [ ] **Step 5:** Commit `feat(dive-log): draw dive rows with the shared list item`.

## Task 8: Equipment and equipment sets

**Files:**
- Create: `lib/features/equipment/presentation/widgets/equipment_list_item.dart`
- Modify: `equipment_list_content.dart` (about line 1480), `equipment_set_tile.dart`
  (builds `EntityListItem` with the folder circle and item count),
  `AssemblyRowFrame` (children indent their row's start padding by
  `Spacing.s24` instead of nesting a card), `global_search_rows.dart`
- Delete: `equipment_list_tile.dart`
- Tests: create `equipment_list_item_test.dart`; update
  `equipment_list_content_test.dart`, `equipment_list_content_assembly.dart`,
  `equipment_list_content_folds.dart`, the `equipment_tile_*_test.dart` files,
  `set_bundle_display_test.dart`.

Slots: leading is the cover photo rounded square or the type icon circle
(alert fill when overdue); subtitle is the full name; trailing is the type
label over the one status line, inside `MaxWidthFraction`; footer is
`AssemblyChips`, `TagChips` (detailed only), `EquipmentOwnerChip`.

- [ ] **Step 1: Write the failing tests:** `'nested assembly child indents and draws no card'`,
  `'overdue item keeps the alert leading and status line'`,
  `'equipment title uses titleMedium, not ListTile bodyLarge'`,
  `'equipment set row shows its item count and a chevron'`.
- [ ] **Step 2:** Run; expect failures.
- [ ] **Step 3:** Implement, wire, delete, port tests.
- [ ] **Step 4:** Run the listed files; expect all pass.
- [ ] **Step 5:** Commit `feat(equipment): draw equipment rows with the shared list item`.

## Task 9: Certifications and courses

**Files:**
- Create: `lib/features/certifications/presentation/widgets/certification_list_item.dart`
- Modify: `certification_list_content.dart` (remove `CertificationListTile`,
  about lines 915-1060), `lib/features/courses/presentation/widgets/course_card.dart`
  (builds `EntityListItem`; its embedded certification row uses
  `showDivider: false`), `global_search_rows.dart`, every `lib/l10n/arb/app_*.arb`
- Tests: create `certification_list_item_test.dart`; update
  `certification_list_content_test.dart`, the three certification tile tests,
  `course_card_test.dart`, `course_list_content_test.dart`.

New l10n keys, in the certifications group of every ARB:
`certifications_listTile_semantics_expired` ("{name}, expired"),
`certifications_listTile_semantics_expiringInDays` ("{name}, expiring in
{days, plural, ...} days"), `certifications_listTile_semantics_issued`
("{name}, issued {date}"). Arabic carries all six plural forms.

Slots: certification leading is `AgencyLogoTile` as a rounded square;
subtitle is credentials and issue date; trailing is the expiry pill. Course
leading is the status icon rounded square with `courseStatusAccent` fill;
subtitle is agency, date and instructor; trailing is the status pill.

- [ ] **Step 1: Write the failing tests:** `'semantics label is localized'` (German),
  `'expiry pill sits in the trailing block'`,
  `'certification title uses titleMedium'`, `'course row has a chevron hidden in selection mode'`.
- [ ] **Step 2:** Run; expect failures.
- [ ] **Step 3:** Implement, add the keys, regenerate l10n
  (`flutter gen-l10n`), wire, port tests.
- [ ] **Step 4:** Run the listed files; expect all pass.
- [ ] **Step 5:** Commit `feat(certifications): draw certification and course rows with the shared list item`.

## Task 10: Species and tracks

**Files:**
- Modify: `lib/features/marine_life/presentation/widgets/seen_species_tile.dart`
  (builds `EntityListItem`, detailed mode: photo rounded square, italic
  scientific name subtitle, sightings stat, chevron), `species_grouped_view.dart`
  (passes selection state; group headers unchanged)
- Modify: `lib/features/tracks/presentation/widgets/track_list_card.dart`,
  `lib/features/gps_log/presentation/widgets/gps_track_list_tile.dart`,
  `NavTrackListRow` (all build `EntityListItem`; the GPS delete button stays
  a live trailing control)
- Modify: `global_search_rows.dart` (species and track rows)
- Tests: update `seen_species_tile_test.dart`, `species_grouped_view_test.dart`,
  `species_page_split_test.dart`, `track_list_card_test.dart`,
  `tracks_page_test.dart`, `nav_track_list_row_test.dart`,
  `gps_track_list_tile_badge_test.dart`.

- [ ] **Step 1: Write the failing tests:** `'species row has a chevron and the selected tint'`,
  `'scientific name is italic'`, `'track row is flat with a divider'`,
  `'GPS delete button works and does not open the track'`.
- [ ] **Step 2:** Run; expect failures.
- [ ] **Step 3:** Implement and port tests.
- [ ] **Step 4:** Run the listed files; expect all pass.
- [ ] **Step 5:** Commit `feat(marine-life): draw species and track rows with the shared list item`.

## Task 11: Dense mode and cleanup

**Files:**
- Modify: the tile switch in `dive_center_list_content.dart`,
  `buddy_list_content.dart`, `trip_list_content.dart`, `site_list_content.dart`,
  `equipment_list_content.dart`: `dense` builds the compact item; the
  unreachable `table` branch is removed.
- Delete: `dense_buddy_list_tile.dart`, `dense_trip_list_tile.dart`,
  `dense_dive_center_list_tile.dart`, `dense_equipment_list_tile.dart`,
  `dense_site_list_tile.dart` and their five tests.
- Modify: `test/shared/widgets/record_list_chevron_adoption_test.dart`: the
  named-file set drops the files that no longer exist and adds
  `lib/shared/widgets/entity_list_item/entity_list_item.dart`.
- Remove `RecordListChevronOverlay` and `kRecordListTileContentPadding` from
  `record_list_chevron.dart` if nothing uses them any more, with their tests.
- Test: `test/shared/widgets/entity_list_item/stored_dense_mode_test.dart`

- [ ] **Step 1: Write the failing test** `'stored dense shows compact rows on the five lists and detailed dives'`
  (Review Focus 4): for each list content, with its view-mode provider at
  `ListViewMode.dense`, the first `EntityListItem` has `mode` compact; for
  dives, detailed.
- [ ] **Step 2:** Run; expect failures.
- [ ] **Step 3:** Implement and delete.
- [ ] **Step 4:** Run the new test and the adoption test; run
  `grep -rn "dense_.*_list_tile\|CompactDiveListTile\|BuddyListTile\b\|SiteListTile\b" lib test`
  and expect no hits.
- [ ] **Step 5:** Commit `refactor(shared-widgets): drop the dense tiles`.

## Task 12: After screenshots and final checks

- [ ] **Step 1:** Re-run Task 0's harness from the scratchpad against the
  branch, saving `<nn>-<screen>-after[...].png`; delete `test/zz_shots`.
- [ ] **Step 2:** Look at every pair: few and many rows, long names, the
  trimix dive, phone and desktop, light, dark and Console. Fix anything that
  overflows or loses information.
- [ ] **Step 3:** `dart format .`, `flutter analyze`, and every test file
  changed on the branch, by path (list them with
  `git diff --name-only origin/main -- test`).
