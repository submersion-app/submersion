# Site Dives with Profiles Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The site page's "Dives at this Site" card shows an overlay of the site's dive profiles and a list of its dives, and the "Photos from dives" card is renamed "Media from dives".

**Architecture:** One capped `getDiveSummaries` read per site feeds the list and the chart. The chart filters it to the statistics scope in memory and draws the Dives list's cached downsampled profiles (`batchProfileCacheProvider`, loaded through `diveProfileBatcherProvider`) with a two-layer custom painter; the highlighted dive draws its full-resolution profile from `diveProfileProvider`. The page keeps its card shell and statistics rows and hands everything below them to one new widget.

**Tech Stack:** Flutter, Riverpod (`FutureProvider.family`), `CustomPainter`, ARB localization (12 locales).

**Spec:** `docs/design/specs/2026-12-04-site-dives-profiles-design.md`

## Global Constraints

- Issue #5365, release v1.8.8.
- Colours from `Theme.of(context).colorScheme`, type from `textTheme`, gaps from `Spacing.sNN`, corners from `Radii.rNN` (`docs/developer/ui-conventions.md`). No colour or size literals in widgets; the painter takes its colours as constructor arguments.
- Depths and times through `unitFormatterProvider` (`formatDepth`, `formatDate`); never a literal "m".
- The chart draws at most 200 dives: `kSiteOverlayMaxDives = 200`. The collapsed list shows 5 rows: `kSiteDivesCollapsedRows = 5`. Expanded pages in 50 rows: `kSiteDivesPageRows = 50`.
- Chart population: summaries with `!excludedFromStats && !isPlanned && !isDraft && !isOpenDraft` and a non-empty cached profile. List population: every summary, unfiltered.
- New user-visible strings go in all 12 `lib/l10n/arb/app_*.arb` files, then `flutter gen-l10n`; the generated files are committed.
- No new repository SQL. As built, `siteDiveCountProvider` was removed rather than left as it was: its only other reader was `SiteListNotifier`'s invalidation, which now refreshes `siteLogbookDiveCountProvider` and `siteDiveSummariesProvider`.
- New code in new files; `site_detail_page.dart` (2400 lines) gains only the call and the count switch.
- No em-dashes anywhere. Commits carry no attribution trailers.
- Local test runs: only the test files a task wrote or changed, by path.

## Review Focus

1. A site whose dives all lack samples: no chart, rows show estimated outlines, no crash on empty geometry. Test in Task 2 (geometry of an empty set) and Task 5 (widget).
2. A site whose newest dive is planned or excluded: the default highlight is the newest drawn dive, not the newest summary. Test in Task 1.
3. A dive with a single sample or zero runtime: geometry never divides by zero (max seconds or max depth of 0). Test in Task 2.
4. More than 200 eligible dives: the note reads "Newest 200 of N" with N from `SiteDiveStatistics.diveCount`, and only 200 lines are drawn. Test in Task 5.
5. A tap far from every line changes nothing; a tap near two lines picks the nearer. Test in Task 2.

---

### Task 1: Site dives providers

**Files:**
- Create: `lib/features/dive_sites/presentation/providers/site_dives_providers.dart`
- Test: `test/features/dive_sites/presentation/providers/site_dives_providers_test.dart`

**Interfaces:**
- Produces:
  - `const int kSiteOverlayMaxDives = 200;`
  - `final siteDiveSummariesProvider = FutureProvider.family<List<DiveSummary>, ({String siteId, int limit})>` : `getDiveSummaries(diverId: <validatedCurrentDiverIdProvider>, filter: DiveFilterState(siteId: siteId), limit: limit, disabledSafetyRules: ref.watch(safetyReviewDisabledRulesProvider))`, default sort (newest first); `ref.invalidateSelfWhen(repository.watchDiveListChanges())`.
  - `final siteLogbookDiveCountProvider = FutureProvider.family<int, String>` : `getDiveCount(diverId: ..., filter: DiveFilterState(siteId: siteId))`, same invalidation.
  - `List<DiveSummary> overlayCandidates(List<DiveSummary> summaries)` : keeps the chart population (Global Constraints), order preserved, at most `kSiteOverlayMaxDives`.

- [ ] **Step 1: Write the failing tests**

`overlayCandidates`: drops excluded, planned, draft and open-draft summaries; keeps order; caps at 200 from 250 eligible; a list whose first summary is planned returns the second first (Review Focus 2). Provider tests with a mock `DiveRepository` (mockito, as in `site_dive_statistics_provider_test.dart`): `siteLogbookDiveCountProvider('s1')` returns what `getDiveCount` returns for `filter.siteId == 's1'`; `siteDiveSummariesProvider((siteId: 's1', limit: 200))` passes `limit: 200` and the site filter.

- [ ] **Step 2: Run, expect FAIL** (`flutter test test/features/dive_sites/presentation/providers/site_dives_providers_test.dart`, file missing)
- [ ] **Step 3: Implement** the four declarations above.
- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Commit** `feat(dive-sites): site dive summaries and logbook count providers`

### Task 2: Overlay geometry

**Files:**
- Create: `lib/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_geometry.dart`
- Test: `test/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_geometry_test.dart`

**Interfaces:**
- Produces `class SiteProfileOverlayGeometry` (immutable):
  - `factory SiteProfileOverlayGeometry.of(Map<String, List<DiveProfilePoint>> profiles)` : `maxSeconds` = largest last timestamp, `maxDepth` = deepest sample; both floored at 1 so nothing divides by zero.
  - `bool get isEmpty` (no profile with at least one point).
  - `Offset toOffset(DiveProfilePoint p, Size size)` : x = `p.timestamp / maxSeconds * width`, y = `p.depth / maxDepth * height` (depth grows downward).
  - `String? nearestDiveId(Offset at, Size size, Map<String, List<DiveProfilePoint>> profiles, {double tolerance = 24})` : smallest point-to-segment distance over each polyline; null when none is within `tolerance` logical pixels.

- [ ] **Step 1: Write the failing tests**: empty map gives `isEmpty` true and no throw from `toOffset`; a single point at depth 0 and time 0 maps to `Offset.zero` (Review Focus 3); `maxSeconds`/`maxDepth` from two dives (3000 s / 18 m and 4200 s / 28 m) are 4200 and 28; `nearestDiveId` picks the nearer of two lines 10 px and 20 px from the tap, and returns null for a tap 40 px from both (Review Focus 5).
- [ ] **Step 2: Run, expect FAIL**
- [ ] **Step 3: Implement**
- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Commit** `feat(dive-sites): geometry for the site profile overlay`

### Task 3: Overlay painters

**Files:**
- Create: `lib/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_painter.dart`
- Test: `test/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_painter_test.dart`

**Interfaces:**
- Consumes: `SiteProfileOverlayGeometry` (Task 2).
- Produces:
  - `class SiteProfileBandPainter extends CustomPainter` : `({required SiteProfileOverlayGeometry geometry, required List<List<DiveProfilePoint>> lines, required Color color})`; strokes every line at 1 logical px, `color.withValues(alpha: bandAlphaFor(lines.length))`; `shouldRepaint` when geometry, lines (identity) or colour change.
  - `double bandAlphaFor(int lineCount)` : 0.6 for one line, falling with count, never below 0.08.
  - `class SiteProfileHighlightPainter extends CustomPainter` : `({required SiteProfileOverlayGeometry geometry, required List<DiveProfilePoint> line, required Color color})`; 2.5 px stroke.

- [ ] **Step 1: Failing tests**: `bandAlphaFor(1) == 0.6`, `bandAlphaFor(400) >= 0.08`, monotonic over 1..400; `shouldRepaint` false for identical inputs and true for a new colour; painting with an empty line list does not throw (use `PictureRecorder` + `Canvas`).
- [ ] **Step 2: Run, expect FAIL**
- [ ] **Step 3: Implement**
- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Commit** `feat(dive-sites): band and highlight painters for the site overlay`

### Task 4: Overlay widget

**Files:**
- Create: `lib/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay.dart`
- Modify: all 12 `lib/l10n/arb/app_*.arb` (new keys below), regenerate with `flutter gen-l10n`
- Test: `test/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_test.dart`

**Interfaces:**
- Consumes: Tasks 2 and 3; `batchProfileCacheProvider`, `diveProfileBatcherProvider`, `diveProfileProvider`, `unitFormatterProvider`.
- Produces `class SiteProfileOverlay extends ConsumerStatefulWidget`:
  `({required List<DiveSummary> candidates, required int eligibleCount, required String? highlightedDiveId, required ValueChanged<String> onHighlight, required ValueChanged<String> onOpen})`.
  - Post-frame on first build and when the candidate ids change: `ref.read(diveProfileBatcherProvider).load(ids)`.
  - Watches `batchProfileCacheProvider.select` over the candidate ids; drawn lines are candidates with a non-empty cached profile. Returns `SizedBox.shrink()` when none.
  - Highlighted line: `diveProfileProvider(id).value` when loaded, else the cached line. The effective highlight is `highlightedDiveId` if drawn, else the first drawn candidate.
  - Height 180. Stack: band in a `RepaintBoundary`, highlight painter above; depth labels at top and bottom of the axis, time labels at start and end (`formatDepth`, minutes).
  - Tap: `geometry.nearestDiveId` then `onHighlight`. A label chip (`colorScheme.primaryContainer` / `onPrimaryContainer`, `Radii.r8`) near the highlighted line's deepest point, kept inside the chart: `#<diveNumber> · <formatDate> · <formatDepth(maxDepth)> · <runtime minutes>`; tapping it calls `onOpen(id)`.
  - When `eligibleCount > kSiteOverlayMaxDives` and 200 lines are drawn: `l10n.diveSites_detail_overlay_newestOf(drawn, eligibleCount)` under the chart.
  - `Semantics(label: l10n.diveSites_detail_overlay_semantics(drawn))` around the chart.
- New ARB keys (English values; translate the rest):
  - `"diveSites_detail_overlay_newestOf": "Newest {shown} of {total}"`
  - `"diveSites_detail_overlay_semantics": "{count, plural, =1{Profile of 1 dive at this site} other{Profiles of {count} dives at this site}}"`

- [ ] **Step 1: Failing widget tests** (override `batchProfileCacheProvider` with a seeded map and `diveProfileBatcherProvider` with a fake whose `load` records ids): two candidates with profiles draw (find both painters); the label shows the first candidate's number; tapping near the second dive's line calls `onHighlight('d2')`; tapping the label calls `onOpen`; candidates whose cached profiles are all empty render nothing (Review Focus 1); 250 candidates with `eligibleCount: 412` show "Newest 200 of 412" (Review Focus 4, candidates capped by Task 1 so pass 200); `load` is called with the candidate ids.
- [ ] **Step 2: Run, expect FAIL**
- [ ] **Step 3: Add ARB keys in all 12 locales, `flutter gen-l10n`, implement the widget**
- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Commit** `feat(dive-sites): overlay of the site's dive profiles`

### Task 5: Site dives section (chart, list, footer) and the page

**Files:**
- Create: `lib/features/dive_sites/presentation/widgets/site_dives/site_dives_section.dart`
- Modify: `lib/features/dive_sites/presentation/pages/site_detail_page.dart:1693-1876` (`_buildDiveStatisticsSection`: count from `siteLogbookDiveCountProvider`, the wrong "unscoped" comment rewritten, `footer()` replaced by `SiteDivesSection`)
- Modify: 12 ARB files; remove `diveSites_detail_stats_viewAllDives` and its `@` entry from each
- Test: `test/features/dive_sites/presentation/widgets/site_dives/site_dives_section_test.dart`
- Modify tests: `test/features/dive_sites/presentation/pages/site_detail_statistics_links_test.dart`, `site_detail_page_test.dart`, and any other test that finds `siteViewAllDivesButton` or overrides `siteDiveCountProvider` for the card (`grep -rln "siteViewAllDivesButton\|siteDiveCountProvider" test`)

**Interfaces:**
- Consumes: Task 1 providers, Task 4 widget, `siteDiveStatisticsProvider` (for `eligibleCount = stats.diveCount`), `DiveListItem`, `openDiveList`, `watchDiveTypeLabelResolver` / `watchDiveTypeShortLabelResolver` / `watchDiveTypeListVisibilityPredicate`.
- Produces `class SiteDivesSection extends ConsumerStatefulWidget` : `({required String siteId, required int totalCount})`; built by the page only when `totalCount > 0`.
  - State: `String? _highlighted`, `int _shown = kSiteDivesCollapsedRows`. Every visit opens collapsed.
  - Reads `siteDiveSummariesProvider((siteId: siteId, limit: max(kSiteOverlayMaxDives, _shown)))`, keeping the last loaded list while a larger limit loads.
  - Overlay from `overlayCandidates(first 200 summaries)`.
  - Rows: `DiveListItem(viewMode: ListViewMode.detailed, margin: EdgeInsets.symmetric(vertical: Spacing.s4), diveNumber: summary.diveNumber ?? index + 1, onTap: () => context.push('/dives/${id}'), ...)`, each wrapped in `MouseRegion(onEnter: highlight that dive)`.
  - Footer (`Wrap`, end-aligned): when `totalCount > 5`, `TextButton` "Show all N" (collapsed, sets `_shown = kSiteDivesPageRows`), "Show more" (expanded with more to show, `_shown += kSiteDivesPageRows`), "Show less" (expanded, back to 5); always `TextButton.icon` "Open in Dives" with key `siteOpenInDivesButton` calling `openDiveList(context, ref, DiveFilterState(siteId: siteId))`.
- New ARB keys:
  - `"diveSites_detail_dives_showAll": "{count, plural, other{Show all {count}}}"`
  - `"diveSites_detail_dives_showMore": "Show more"`
  - `"diveSites_detail_dives_showLess": "Show less"`
  - `"diveSites_detail_dives_openInDives": "Open in Dives"`

- [ ] **Step 1: Failing tests**: with 7 summaries, 5 rows show and "Show all 7" appears; tapping it shows 7 rows and "Show less"; with 3 summaries no Show all, "Open in Dives" present and routes to the dive list; tapping a row pushes `/dives/<id>`; a site whose summaries all lack samples shows rows but no `SiteProfileOverlay` painters (Review Focus 1); the page's count line reads the logbook count (override `siteLogbookDiveCountProvider` to 52 and `siteDiveStatisticsProvider` with `diveCount: 47`: "52 dives logged"); the overlay's highlight defaults to the newest drawn dive when the newest summary is planned (Review Focus 2).
- [ ] **Step 2: Run, expect FAIL**
- [ ] **Step 3: Implement the section, wire the page, add and remove ARB keys, `flutter gen-l10n`, update the existing tests**
- [ ] **Step 4: Run the new test file and every modified test file by path, expect PASS**
- [ ] **Step 5: Commit** `feat(dive-sites): show the site's dives and their profiles on the site page`

### Task 6: Rename "Photos from dives" to "Media from dives"

**Files:**
- Modify: all 12 `lib/l10n/arb/app_*.arb`: values of `media_siteDivePhotos_title`, `media_siteDivePhotos_titleWithCount`, `siteDetailSection_divePhotos_description` (English: "Media from dives", "Media from dives ({count})", "Media from the dives logged at this site"); regenerate.
- Modify: doc comments that say "Photos from dives" in `lib/core/constants/site_detail_sections.dart` and `lib/features/media/presentation/widgets/site_dive_photos_card.dart`.
- Modify tests that find the old text: `grep -rln "Photos from dives" test`.

- [ ] **Step 1: Update the tests' expected text to "Media from dives", run them, expect FAIL**
- [ ] **Step 2: Change the ARB values in every locale, `flutter gen-l10n`**
- [ ] **Step 3: Run the same files, expect PASS**
- [ ] **Step 4: Commit** `feat(media): call the site card Media from dives`

### Task 7: Verify and finish

- [ ] `dart format .`, `flutter analyze` (no issues)
- [ ] Run every test file written or changed in Tasks 1 to 6, by path
- [ ] After screenshots with the throwaway golden harness (sites with 6 and 400 dives, light and dark, phone and desktop), never committed
- [ ] Grep the diff for the em-dash character (U+2014) and for attribution text; none
