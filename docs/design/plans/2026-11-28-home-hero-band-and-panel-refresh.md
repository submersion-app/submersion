# Home hero band and panel refresh Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace Home's slim header with a collapsing ocean hero band, and give every Home panel an accent, a refreshed frame, better empty states and a second layer of facts.

**Architecture:** The band is one pinned `SliverPersistentHeader` whose delegate folds the greeting row away as `shrinkOffset` grows, leaving the + menu and status lights on the ocean. `HomePanel` takes an icon and a `FeatureAccentColors` key and publishes the resolved accent to its content through an `InheritedWidget`, so charts and headline numbers pick it up without new parameters. New facts come from small additions to existing queries plus pure helpers that gate every comparison on enough data.

**Tech Stack:** Flutter, Riverpod (`lib/core/providers/provider.dart`), Drift `customSelect`, `flutter_test`, ARB l10n (11 locales, `flutter gen-l10n`).

**Spec:** `docs/design/specs/2026-11-28-home-hero-band-and-panel-refresh-design.md`

## Global Constraints

- One PR for the whole refresh; open the issue "Home refresh: hero band, panel colour and density" first and put `Closes #<n>` in the PR body.
- Panel row heights, width classes, packing and presets do not change.
- Accent colour only on icons, large headline numbers (at least 18 pt, or 14 pt bold, at text scale 1) and chart marks. Small text stays `onSurface` / `onSurfaceVariant`.
- `lib/core/theme/` is read only.
- Rolling periods: "the last 12 months" against the 12 before, counted back from `clock.now()`. Never calendar years. Share changes are in percentage points.
- A comparison needs at least 5 dives in each period; a busiest month needs at least 2 months with dives. Where a rule says no, the line is omitted.
- Every number through the active diver's `UnitFormatter`.
- Every control keeps a 44 by 44 hit area. Each panel stays one semantics node (title, headline value).
- New strings in all 11 ARB files under `lib/l10n/arb/`, then `flutter gen-l10n`.
- No em-dashes anywhere. No file over 800 lines.
- Local test runs: only the test files a task writes or changes, by path. Never a folder or the suite.
- Run `dart format` on changed files before each commit.
- Before any code changes, capture the "before" screenshots listed in Task 10 Step 2 (the maintainer's standing rule), and keep them for the PR.

## Review Focus

1. A diver scrolled to the bottom of a long Home with an expired insurance light: the light must still be visible and tappable in the collapsed bar. (Task 8 test `collapsed bar keeps a hidden safety light tappable`.)
2. A brand-new diver (empty log): no panel shows a "Log a dive" or other action button; only the first-dive panel acts. (Task 3 test `empty log shows no actions on dive-driven panels`.)
3. A diver with 4 dives in the last year and 30 the year before: no "Nitrox up N points" line, not "+0". (Task 4 tests on both sides of 5.)
4. A 320 pt phone at text scale 2 with a long first name and 15,000 dives: the band, collapsed bar and Key numbers do not overflow. (Task 8 test `band fits a 320 pt phone at text scale 2`.)
5. Dark Console and light Tropical presets: every accent Home uses is at least 3:1 on the panel fill, and neutral chips on the ocean are readable. (Task 1 contrast test; Task 7 chip contrast test.)

---

### Task 1: Panel accents and their contrast

**Files:**
- Create: `lib/features/dashboard/presentation/home_panel_accent.dart`
- Test: `test/features/dashboard/presentation/home_panel_accent_test.dart`

**Interfaces:**
- Produces:
  - `abstract final class HomeAccentKeys` with `static const String dives = 'dives', insights = 'insights', equipment = 'equipment', trips = 'trips', sites = 'sites', buddies = 'buddies', species = 'species', media = 'media', courses = 'courses', planning = 'planning', transfer = 'transfer', dashboard = 'dashboard';` and `static const List<String> all`.
  - `Color homeAccent(ThemeData theme, String key)`: `FeatureAccentColors.resolve(theme).of(key) ?? theme.colorScheme.primary`.
  - `Color homePanelFill(ThemeData theme)`: `theme.colorScheme.surfaceContainerLow`.

- [ ] **Step 1: Write the failing test**

```dart
test('every Home accent is at least 3:1 on the panel fill in every preset', () {
  for (final preset in AppThemeRegistry.presets) {
    for (final b in Brightness.values) {
      final theme = AppThemeRegistry.resolveTheme(preset, b);
      for (final key in HomeAccentKeys.all) {
        expect(
          contrastRatio(homeAccent(theme, key), homePanelFill(theme)),
          greaterThanOrEqualTo(3.0),
          reason: '${preset.id} $b $key',
        );
      }
    }
  }
});
test('an unknown key falls back to the primary colour', () { ... });
```

- [ ] **Step 2:** Run `flutter test test/features/dashboard/presentation/home_panel_accent_test.dart`; expect FAIL (file missing).
- [ ] **Step 3:** Implement the file as in Interfaces.
- [ ] **Step 4:** Run the test; expect PASS. If any key fails 3:1, stop and report it: the spec forbids changing the palette.
- [ ] **Step 5:** Commit `feat(dashboard): resolve Home panel accents from the feature palette`.

### Task 2: The refreshed panel frame

**Files:**
- Modify: `lib/features/dashboard/presentation/widgets/home_panel.dart`
- Modify: `lib/features/dashboard/presentation/widgets/home_charts.dart` (default colours)
- Modify: every `HomePanel(` call site: `panels/activity_calendar_panel.dart`, `coming_due_panel.dart`, `conditional_panels.dart` (6), `depth_mix_panel.dart`, `distribution_panels.dart`, `dives_per_month_panel.dart`, `first_dive_panel.dart`, `gear_service_panel.dart`, `key_numbers_panel.dart`, `latest_profile_panel.dart`, `latest_vs_average_panel.dart` (2), `next_trip_panel.dart`, `ranking_panels.dart` (2), `recent_dives_panel.dart`, `recent_outings_panel.dart`, `sac_trend_panel.dart`, `species_seen_panel.dart`; and `widgets/quick_actions_card.dart` if it uses the frame
- Test: `test/features/dashboard/presentation/widgets/home_panel_test.dart`, `test/features/dashboard/presentation/widgets/home_charts_test.dart`

**Interfaces:**
- Consumes: `homeAccent`, `homePanelFill`, `HomeAccentKeys` (Task 1).
- Produces:
  - `HomePanel({required String title, required IconData icon, required String accentKey, required String semanticsValue, required Widget child, String? trailing, VoidCallback? onTap, EdgeInsetsGeometry padding, HomePanelFit fit})`.
  - `static Color? HomePanel.accentOf(BuildContext context)`: the accent of the nearest enclosing panel, via a private `InheritedWidget` `_HomePanelScope` the frame wraps its content in.
  - `HomeBars`, `HomeSparkline`, `HomeBarRow` (tone `accent`) default to `HomePanel.accentOf(context) ?? scheme.primary`.

Accent per panel, from the spec's table: Recent outings, Recent dives, Latest profile, Latest vs average, On this day: `dives`. Dives per month, Activity calendar, SAC trend, Depth mix, Gas mix, Dive types: `insights`. Gear service, Coming due: `equipment`. Next trip: `trips`. Top sites, Recent sites map: `sites`. Top buddies: `buddies`. Species seen: `species`. Photo ribbon: `media`. Courses: `courses`. Pre-dive: `planning`. Waiting for download: `transfer`. Quick actions, first dive: `dashboard`. Key number tiles: Dives, Last dive, Time under: `dives`; Avg SAC/RMV, Avg depth, Deepest this year: `insights`; Species: `species`; Next trip: `trips`. Icons: pick from Material `Icons.*` already used for the same area elsewhere in the app.

- [ ] **Step 1: Write the failing tests** in `home_panel_test.dart`:
  - `title is shown in sentence case with its icon`: pump `HomePanel(title: 'Gas mix', icon: Icons.science_outlined, accentKey: HomeAccentKeys.insights, ...)`; expect `find.text('Gas mix')` (not `'GAS MIX'`) and `find.byIcon(Icons.science_outlined)`, and the icon's colour equals `homeAccent(theme, 'insights')`.
  - `content reads the panel accent`: a child `Builder` captures `HomePanel.accentOf(context)`; expect it equals `homeAccent(theme, 'insights')`.
  - `semantics label is still title then value`: expect label `'Gas mix, Air 72%'`.
  - `frame uses the low container fill with an outline and 12 pt radius`: find the frame `Material`, expect `color == scheme.surfaceContainerLow` and a `RoundedRectangleBorder` with radius 12 and side colour `scheme.outlineVariant`.
  
  In `home_charts_test.dart`: `HomeBars inside a panel paints in the panel accent` (read the painter's colour from the `CustomPaint`).
- [ ] **Step 2:** Run both test files; expect FAIL.
- [ ] **Step 3:** Implement the frame: title `titleSmall` weight 500 in `onSurface`, 16 pt icon in the accent before it, no `toUpperCase`, fill `homePanelFill`, 1 px `outlineVariant` side, radius 12. Wrap content in `_HomePanelScope`. Update chart defaults. Update every call site with its icon and key. In the Key numbers tiles, headline values that are at least 18 pt take the tile's accent; comparison lines keep their current colours unless they are below 18 pt, in which case they move to `onSurfaceVariant`.
- [ ] **Step 4:** Run the two test files, then each test file in `test/features/dashboard/presentation/panels/` by path (one `flutter test <file>` per file, never the folder), updating any expectation that reads an upper-case panel title to sentence case.
- [ ] **Step 5:** Commit `feat(dashboard): give Home panels an accent icon, sentence-case titles and a lifted frame`.

### Task 3: Empty states as invitations

**Files:**
- Modify: `lib/features/dashboard/presentation/widgets/home_panel.dart` (`HomePanelAsync`)
- Create: `lib/features/dashboard/presentation/widgets/home_panel_empty.dart`
- Modify: `panels/gear_service_panel.dart`, `panels/ranking_panels.dart`
- Modify: ARB files (strings below)
- Test: `test/features/dashboard/presentation/widgets/home_panel_empty_test.dart`, `test/features/dashboard/presentation/panels/readiness_panels_test.dart`, `test/features/dashboard/presentation/pages/dashboard_page_test.dart`

**Interfaces:**
- Consumes: `HomePanel.accentOf` (Task 2).
- Produces:
  - `class HomePanelEmptyAction { final String label; final VoidCallback onTap; }`
  - `class HomePanelEmpty extends StatelessWidget { const HomePanelEmpty({required IconData icon, required String text, HomePanelEmptyAction? action}); }`: accent icon (24 pt), one line of `bodySmall` text in `onSurfaceVariant` (max 2 lines), and a `FilledButton.tonal` when `action` is set, centred.
  - `HomePanelAsync` gains `IconData? emptyIcon` and `HomePanelEmptyAction? emptyAction`; when `emptyIcon` is null it shows today's single line (unchanged for callers not migrated).
  - `bool homeLogIsEmpty(WidgetRef ref)`: `ref.watch(diveStatisticsProvider).value?.totalDives == 0` (the page's existing `noDives` test), shared by the page and panels.

Actions (only when the log is not empty): Gear service with no gear, "Add gear" to `/equipment/new`; Top buddies with no buddies, "Add a buddy" to `/buddies/new`. Every other panel: icon and line, no action.

Strings: `dashboard_panel_addGear` "Add gear", `dashboard_panel_addBuddy` "Add a buddy".

- [ ] **Step 1: Write the failing tests:**
  - `HomePanelEmpty shows icon, text and a tonal button that fires`.
  - `HomePanelEmpty without an action shows no button`.
  - In `readiness_panels_test.dart`: `gear service with no gear offers Add gear`, tapping navigates to `/equipment/new`.
  - In `dashboard_page_test.dart`: `empty log shows no actions on dive-driven panels`: with zero dives, `find.byType(FilledButton)` inside panels other than the first-dive panel is empty, and `find.text('Add gear')` is absent.
- [ ] **Step 2:** Run the three files; expect FAIL.
- [ ] **Step 3:** Implement, passing `emptyIcon: <panel icon>` from every panel using `HomePanelAsync`, and the two actions gated on `!homeLogIsEmpty(ref)`. Add the strings to all 11 ARB files; run `flutter gen-l10n`.
- [ ] **Step 4:** Run the three files; expect PASS.
- [ ] **Step 5:** Commit `feat(dashboard): Home empty states invite the next step`.

### Task 4: Rules for when a comparison shows

**Files:**
- Create: `lib/features/dashboard/presentation/home_trend_rules.dart`
- Test: `test/features/dashboard/presentation/home_trend_rules_test.dart`

**Interfaces:**
- Consumes: `MonthCount` (`providers/home_panel_data.dart`), `DistributionSegment` (insights repository).
- Produces:
  - `const int homeMinDivesPerPeriod = 5;`
  - `bool homeCanCompare(int recent, int prior)`: both at least 5.
  - `({DateTime start, DateTime end}) homeRollingYear(DateTime now, {int yearsBack = 0})`: the 12 months ending at the start of tomorrow, shifted back by `yearsBack` years.
  - `MonthCount? homeBusiestMonth(List<MonthCount> months)`: the month with the most dives (latest on a tie), or null when fewer than 2 months have dives.
  - `class HomeShareShift { final String label; final int points; }` (`points` rounded, signed).
  - `HomeShareShift? homeTopShareShift(List<DistributionSegment> recent, List<DistributionSegment> prior)`: null unless `homeCanCompare(sum(recent.count), sum(prior.count))`; the segment with the largest recent share, its percentage minus the same label's prior percentage (0 when absent), rounded; null when the rounded change is 0.
  - `double? homeHalvesChange(List<double> series)`: mean of the second half minus mean of the first half (first half = first `n ~/ 2` points); null unless each half has at least 5 points.

- [ ] **Step 1: Write the failing tests**, including the edges: `homeCanCompare(4, 30)` false, `(5, 5)` true; busiest month null with one active month, Jul with Jul 6 and Mar 6 and Jul later; share shift null at 4 recent dives, `+9` for Nitrox 37% vs 28%, null when unchanged; halves change null at 9 points, correct at 10 and 30; `homeRollingYear(DateTime(2026, 1, 3))` starts 2025-01-04 and ends 2026-01-04.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement as specified.
- [ ] **Step 4:** Run; expect PASS.
- [ ] **Step 5:** Commit `feat(dashboard): one set of rules for when Home shows a comparison`.

### Task 5: Data for the new facts

**Files:**
- Modify: `lib/features/dive_log/data/repositories/dive_repository_impl.dart` (`TopSiteStat`, top-sites query near line 4771)
- Modify: `lib/features/insights/data/repositories/insights_repository.dart` (`getTopBuddies`, near line 1793)
- Modify: `lib/features/dashboard/presentation/providers/home_panel_providers.dart`, `providers/home_panel_data.dart` (`HomeKeyNumbers`)
- Test: `test/features/dive_log/data/repositories/dive_statistics_filter_test.dart`, `test/features/insights/data/repositories/top_buddies_excluded_test.dart`, `test/features/dashboard/presentation/providers/home_panel_providers_db_test.dart`

**Interfaces:**
- Consumes: `homeRollingYear`, `homeTopShareShift`, `HomeShareShift` (Task 4).
- Produces:
  - `TopSiteStat.lastDiveDate` (`DateTime?`, optional named param, default null) filled from `MAX(d.dive_date_time)`, read the way the same method reads `first_dive_date`.
  - `getTopBuddies` fills `RankingItem.date` from `MAX(d.dive_date_time)`.
  - `final homeGasMixShiftProvider = FutureProvider<HomeShareShift?>`, `final homeDiveTypesShiftProvider = FutureProvider<HomeShareShift?>`: each calls its distribution twice with `DiveFilterState(startDate:, endDate:)` from `homeRollingYear(clock.now())` and `yearsBack: 1`, then `homeTopShareShift`. Same `invalidateSelfWhen(repository.watchInsightsChanges())` as their siblings.
  - `HomeKeyNumbers.lastDiveMaxDepth` (`double?`) and `HomeKeyNumbers.lastDiveRuntime` (`Duration?`) from the newest dive in `homeKeyNumbersProvider`, using the same runtime value `RecentDivesPanel` shows.

- [ ] **Step 1: Write the failing tests:** top sites carry the latest dive's date; top buddies carry the latest shared dive's date; the gas mix shift provider returns `+9` for a seeded log (Nitrox 37% this rolling year vs 28% the one before, 10 dives each) and null with 4 recent dives; key numbers carry the newest dive's depth and runtime. Use `withClock` for "now".
- [ ] **Step 2:** Run the three files; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the three files plus `test/features/insights/presentation/pages/insights_overview_page_test.dart` (constructs `TopSiteStat`); expect PASS.
- [ ] **Step 5:** Commit `feat(dashboard): data for Home's last-dived dates, share shifts and last dive numbers`.

### Task 6: Distribution panels gain counts, a ring and a headline

**Files:**
- Create: `lib/features/dashboard/presentation/widgets/home_share_ring.dart`
- Modify: `panels/distribution_panels.dart`, `panels/depth_mix_panel.dart`, `panels/dives_per_month_panel.dart`, `widgets/home_charts.dart` (`HomeBars.valueLabels`)
- Modify: ARB files
- Test: `test/features/dashboard/presentation/panels/trend_panels_test.dart`, `test/features/dashboard/presentation/widgets/home_charts_test.dart`

**Interfaces:**
- Consumes: `homeGasMixShiftProvider`, `homeDiveTypesShiftProvider`, `homeBusiestMonth`, `HomePanel.accentOf`.
- Produces:
  - `HomeShareRing({required List<double> fractions, required List<Color> colors, double size = 64})`: a donut, 8 pt stroke, no labels.
  - `HomeBars` gains `List<String> valueLabels` (default empty), drawn small above each bar in `onSurfaceVariant`.

Content:
- Gas mix and Dive types (`_SharesPanel`): ring beside the rows (colours as the rows; Dive types uses the accent at decreasing opacity, 1.0 / 0.7 / 0.45); each row's value becomes `'72% · 179'`; a last line from the shift: `dashboard_panel_shareShiftUp` "{label} up {points} points in the last 12 months" / `dashboard_panel_shareShiftDown` "{label} down {points} points in the last 12 months", omitted when null. The ring is dropped below 260 pt panel width so the rows keep their room.
- Depth mix: `valueLabels` are the band counts; `trailing` is `dashboard_panel_depthMost` "Most: {band}" for the band with the most dives (the shallower on a tie).
- Dives per month: `trailing` is `dashboard_panel_monthsSummary` "{count} in the last 12 months" plus, when `homeBusiestMonth` is non-null, `dashboard_panel_busiest` " · busiest {month}, {count}" with the month as a short localized month name.

- [ ] **Step 1: Write the failing tests:** gas mix row reads `'72% · 179'` and the shift line reads "Nitrox up 9 points in the last 12 months"; no shift line when the provider yields null; depth mix shows each band's count and "Most: 10-20 m" (metric) and the feet form under imperial settings; dives per month trailing with and without a busiest month; `HomeBars` paints value labels.
- [ ] **Step 2:** Run the two files; expect FAIL.
- [ ] **Step 3:** Implement; add strings to all 11 ARB files; `flutter gen-l10n`. Semantics values gain the counts.
- [ ] **Step 4:** Run; expect PASS, including the existing text-scale-2 overflow tests in `trend_panels_test.dart`.
- [ ] **Step 5:** Commit `feat(dashboard): counts, rings and headlines on Home's distribution panels`.

### Task 7: List and trend panels gain their facts

**Files:**
- Modify: `panels/ranking_panels.dart`, `panels/latest_vs_average_panel.dart`, `panels/sac_trend_panel.dart`, `panels/activity_calendar_panel.dart`, `panels/key_numbers_panel.dart`, `widgets/home_charts.dart` (`HomeBarRow.marker`)
- Modify: ARB files
- Test: `test/features/dashboard/presentation/panels/trend_panels_test.dart`, `logbook_panels_test.dart`, `key_numbers_panel_test.dart`, `widgets/home_charts_test.dart`

**Interfaces:**
- Consumes: `TopSiteStat.lastDiveDate`, `RankingItem.date`, `homeHalvesChange`, `HomeKeyNumbers.lastDiveMaxDepth`, `lastDiveRuntime`.
- Produces: `HomeBarRow` gains `double? marker` (0 to 1), a 2 pt tick across the track at that fraction.

Content:
- Top sites, Top buddies: each row's value becomes `'{count} · {date}'` with the date in the app's short date format; just the count when the date is null.
- Latest vs average: each bar gets `marker: 0.5` when it has an average (the bar already puts the average at the middle).
- SAC trend: `trailing` becomes "avg {value} {unit}" plus, when `homeHalvesChange` is non-null, " · {signed change}" in the lane's unit.
- Activity calendar: trailing appends `dashboard_panel_monthsActive` " · {active} of {months} months" (months with at least one dive in the window).
- Last dive tile: the site and date line gains " · {depth} · {runtime}" when the tile is wide enough; it drops first (lay out with a `LayoutBuilder` and a measured `TextPainter`, or a second line that is omitted when it would clip).

- [ ] **Step 1: Write the failing tests:** ranking rows with and without dates; latest vs average marker present only with an average; SAC trailing with change at 10 points and without at 9; calendar "9 of 12 months"; last dive tile shows depth and runtime at 400 pt width in metric and imperial and omits them at a 160 pt tile without overflow.
- [ ] **Step 2:** Run the four files; expect FAIL.
- [ ] **Step 3:** Implement; strings in all 11 ARB files; `flutter gen-l10n`.
- [ ] **Step 4:** Run; expect PASS.
- [ ] **Step 5:** Commit `feat(dashboard): last-dived dates, averages and activity on Home's list and trend panels`.

### Task 8: The collapsing hero band

**Files:**
- Create: `lib/features/dashboard/presentation/widgets/home_hero_band.dart` (the delegate and band)
- Modify: `widgets/hero_header.dart` (becomes the band's top row, `HeroGreetingRow`, without its own `OceanBackground`), `widgets/home_light_chip.dart` (`onOcean`), `widgets/home_header_bar.dart` (keep and export `HomeQuickActionsMenu`, `homeWideLights`, `homePhoneLightChips`; thread `onOcean`), `pages/dashboard_page.dart`
- Modify: ARB files
- Test: `test/features/dashboard/presentation/widgets/home_hero_band_test.dart`, `hero_header_test.dart`, `home_light_chip` cases in `home_status_lights_test.dart`, `pages/dashboard_page_test.dart`

**Interfaces:**
- Consumes: `HeroDiverAvatar`, `OceanBackground`, `HomeQuickActionsMenu`, `homeWideLights`, `homePhoneLightChips`, `careerTotalsProvider`, `daysSinceLastDiveProvider`.
- Produces:
  - `class HomeHeroBandDelegate extends SliverPersistentHeaderDelegate { const HomeHeroBandDelegate({required this.maxHeight, required this.minHeight}); }`
  - `double homeHeroMaxHeight(BuildContext context)`: 130 on tablet and desktop tiers, 120 on phone, times the text scale clamped to 1.0 to 1.6 (as `homeRowHeight`).
  - `const double homeHeroMinHeight = 56;`
  - `HomeLightChip(light, {bool dense, bool onOcean = false})`: on ocean, neutral and ok tones use fill `Color(0xFFE1F5EE)` with text and icon `Color(0xFF085041)`; warn and alert keep their swatches.
  - `homeWideLights(context, ref, {bool onOcean = false})`, `homePhoneLightChips(context, ref, {bool onOcean = false})`.
  - `HomeQuickActionsMenu({bool onOcean = false})`: on ocean, a white circular button with the + in `Color(0xFF0F6E56)`.

Behaviour:
- Expanded: `OceanBackground` (radius 20, margin 12 on the sides and top) holding `HeroGreetingRow` (avatar, greeting, second line, quiet stats from 800 pt, logo) above the lights row (`HomeQuickActionsMenu(onOcean: true)`, then lights on ocean: wide list from tablet, phone short form on phone, retry chip on error).
- Second line: below 800 pt, today's headline stats (`_buildHeadlineStats`, joined with " · ", never split onto lines); from 800 pt, `dashboard_hero_lastDive` "Last dive {days} days ago at {site}" (or today's no-dives line). Dropped when it would not fit on one line.
- Collapse: `t = (shrinkOffset / (maxExtent - minExtent)).clamp(0, 1)`. The greeting row's opacity is `1 - t` and its height `(1 - t) * (maxExtent - minExtent)`; corners go from 20 to 0 on top and stay 20 at the bottom; margins go to 0. At `t == 1` a 32 pt `HeroDiverAvatar` sits at the trailing end of the lights row. `TickerMode(enabled: t < 1)` wraps the `OceanBackground`.
- Semantics: the band keeps the label `dashboard_semantics_greetingBanner`.
- Page: the slivers become demo card, `SliverPersistentHeader(pinned: true, delegate: HomeHeroBandDelegate(...))`, species banner, grid. `HomeHeaderBar` and `HomeStatusStrip` are no longer built; `PauseWhenScrolledAway` is no longer used here.

- [ ] **Step 1: Write the failing tests** in `home_hero_band_test.dart`:
  - `expanded band shows greeting, totals, logo, + menu and lights`.
  - `collapsed bar keeps the lights and avatar and drops the greeting` (scroll the page by 400).
  - `collapsed bar keeps a hidden safety light tappable` (an expired-insurance light hidden in settings still shows and its tap fires).
  - `ocean stops ticking when fully collapsed` (`TickerMode.of` false below the band at t = 1).
  - `band fits a 320 pt phone at text scale 2` with a 30-character first name and 15,000 dives (no overflow exceptions), expanded and collapsed.
  - `+ menu opens its actions on the ocean`; `retry chip shows when lights fail`.
  - In `home_status_lights_test.dart`: `neutral chip on ocean meets 4.5:1` (`contrastRatio` of fg on fill).
  - In `dashboard_page_test.dart`: `page builds the hero band and no compact bar or strip` at phone and desktop widths; `pull to refresh still reloads career totals`.
- [ ] **Step 2:** Run the four files; expect FAIL.
- [ ] **Step 3:** Implement; add `dashboard_hero_lastDive` to all 11 ARB files; `flutter gen-l10n`.
- [ ] **Step 4:** Run; expect PASS.
- [ ] **Step 5:** Commit `feat(dashboard): a hero band that collapses into a teal bar of status lights`.

### Task 9: Remove the compact header and the header setting

**Files:**
- Delete: `lib/features/dashboard/presentation/home_header_style.dart`, `widgets/home_banner_row.dart`, `widgets/pause_when_scrolled_away.dart` (if nothing else uses it), and `HomeHeaderBar`, `HomeStatusStrip`, `_DiverSwitcher`, `_AboutLogo` from `widgets/home_header_bar.dart` (rename the file to `home_quick_actions_and_lights.dart` if only shared pieces remain)
- Delete tests: `test/features/dashboard/presentation/home_header_style_test.dart`, `widgets/home_banner_row_test.dart`, `widgets/home_header_bar_test.dart` cases for the bar (keep and move cases for `HomeQuickActionsMenu` and the light builders)
- Modify: `lib/features/settings/presentation/providers/settings_providers.dart` (drop `homeHeaderStylePhone`, `homeHeaderStyleWide`, their keys, load, setters), `lib/features/settings/presentation/pages/home_appearance_page.dart` (drop the Header section), `test/helpers/mock_providers.dart`, and the tests listed by `grep -rln "homeHeaderStyle\|HomeHeaderStyle" test`
- Modify: ARB files (remove the seven `settings_homeHeader_*` strings and their `@` entries in all 11 locales, plus any `dashboard_header_*` string no code uses after this task)
- Modify: `docs/user/dashboard.md`, `docs/user/settings.md`, `docs/user/how-to-customize-display.md`

**Interfaces:**
- Consumes: Task 8's page no longer referencing the removed widgets.
- Produces: nothing new.

- [ ] **Step 1: Write the failing test** in `test/features/settings/presentation/pages/home_appearance_page_test.dart`: `Settings > Home has no Header section` (no `'Header'`, `'Compact'`, `'Banner'` text).
- [ ] **Step 2:** Run it; expect FAIL.
- [ ] **Step 3:** Remove the code, strings and tests above; `flutter gen-l10n`; `grep -rn "homeHeaderStyle\|HomeHeaderStyle\|HomeBannerRow\|HomeHeaderBar\b\|HomeStatusStrip\|settings_homeHeader" lib test` returns nothing. Update the three user docs: the band and its collapse replace the two header styles; the Header setting is gone.
- [ ] **Step 4:** Run every test file this task modified, by path, plus `test/features/settings/presentation/providers/every_setter_waits_for_load_test.dart`; expect PASS. Run `flutter analyze lib/features/dashboard lib/features/settings test/features/dashboard test/features/settings test/helpers`; expect no issues.
- [ ] **Step 5:** Commit `refactor(dashboard): drop the compact header and the Home header setting`.

### Task 10: Screenshots, format and PR

**Files:** none in the repo beyond formatting.

- [ ] **Step 1:** `dart format` every changed Dart file; confirm `git diff --stat` shows no stray changes.
- [ ] **Step 2:** Using the before shots taken at the start, capture the matching after shots of Home: desktop light and dark, phone light and dark, phone scrolled (collapsed bar), an empty log, and Settings > Home. Follow the project's screenshot route (secret gist `PR screenshots: submersion-app/submersion`, current numbered gist); do not launch a dev build while the maintainer's sync is set up; ask if no safe route exists.
- [ ] **Step 3:** Open the issue, push, open the PR with `Closes #<n>`, the screenshots embedded, and no attribution lines.
