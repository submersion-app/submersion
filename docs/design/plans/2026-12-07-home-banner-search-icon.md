# Home Banner Search Icon Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Home welcome banner shows search as the round magnifying-glass button at every desktop width; phones and tablets keep no search.

**Architecture:** `HeroSearchButton` keeps only its icon form. `HeroHeader` drops the pill: desktop always shows greeting, stats, search, logo. A `LayoutBuilder` keeps the greeting's own 320-point slot from a 960-point desktop row (so names wrap no sooner than beside the pill) and shares the row a third to two thirds below it; the phone row is unchanged.

**Tech Stack:** Flutter, Riverpod, flutter_test.

**Spec:** docs/design/specs/2026-12-07-home-banner-search-icon-design.md (issue #5475)

## Global Constraints

- Colours and sizes come from the existing constants (`HeroSearchButton.fill`, `HeroSearchButton.iconColor`, 44-point drawn size); no new literals.
- The button opens global search with the caret in its field, as today.
- The tooltip names the shortcut where there is a keyboard (`shortcutLabel` returns non-null), from the localized `dashboard_hero_searchWithShortcut(label, shortcut)`; otherwise the label alone.

## Review Focus

- A 320 phone with a long first name and 15,000 dives: no overflow, no search.
- Text scale 1.6 at desktop widths: no overflow.
- A wide desktop banner (1600): the stats take the freed room, nothing stretches the button.
- Screen readers hear one "search" button, not two.
- A diver with no dives on a phone: still no search.

---

### Task 1: Icon-only HeroSearchButton

**Files:**
- Modify: `lib/features/dashboard/presentation/widgets/hero_search_button.dart`
- Test: `test/features/dashboard/presentation/widgets/hero_search_button_test.dart`

**Interfaces:** Produces `const HeroSearchButton({super.key})` (the `compact` parameter, `pillMinWidth`, `pillMaxWidth` go); `pillFill` and `labelColor` become `fill` and `iconColor`; keeps `shortcutLabel(TargetPlatform)`.

- [ ] Step 1: Replace the pill tests with: any slot width (100 and 800) shows one `IconButton` with `Icons.search`, drawn 44 points square; tapping it opens search with the caret pending; the tooltip is `'<label> (Cmd+F)'` on macOS, `'<label> (Ctrl+F)'` on Windows and Linux, the label alone elsewhere (`TargetPlatformVariant.all()`); one semantics button carrying that tooltip on every platform.
- [ ] Step 2: Run the file; the tooltip and wide-slot tests fail.
- [ ] Step 3: Remove `_pill`, the `LayoutBuilder` and `compact`; build the tooltip from `shortcutLabel(defaultTargetPlatform)` and `dashboard_hero_searchWithShortcut`.
- [ ] Step 4: Run the file; all pass.

### Task 2: Banner rows

**Files:**
- Modify: `lib/features/dashboard/presentation/widgets/hero_header.dart`
- Test: `test/features/dashboard/presentation/widgets/hero_header_layout_test.dart`

**Interfaces:** Consumes `HeroSearchButton()` from Task 1.

- [ ] Step 1: Replace the pill-specific layout tests (pill right of stats, 300 cap, startup-width pill) with: at 900, 1089, 1300 and 1600 desktop widths the search button sits between the stats and the logo; at 1089 and 1300 the greeting keeps its 320-point slot; at 900 it shares the row with the stats, the stats twice its width; phone banners (400 with 412 dives, 500 with 15,000 and with none) show no search; text scale 1.6 at 800, 1000, 1160 does not overflow and shows the button.
- [ ] Step 2: Run the file; the desktop icon tests fail.
- [ ] Step 3: Drop the pill row and `_statsMaxWidth`. Keep the `LayoutBuilder` and `_greetingSlot({required bool ownWidth, required Widget child})`: `ownWidth` is `isDesktop && constraints.maxWidth >= _greetingSlotRowWidth` (960), giving `ConstrainedBox(maxWidth: _greetingMaxWidth)` (320), else `Expanded`. Desktop adds `Expanded(flex: 2, child: _QuietStats())`, a 12 gap and `HeroSearchButton()`, all inside the desktop branch.
- [ ] Step 4: Run the layout test, `hero_header_test.dart` and `hero_search_button_test.dart`; all pass. `dart format .`, `flutter analyze`.
- [ ] Step 5: Commit `feat(dashboard): Home banner search as an icon at every desktop width`.
