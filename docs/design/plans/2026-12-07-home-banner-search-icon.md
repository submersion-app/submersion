# Home Banner Search Icon Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Home welcome banner shows search as the round magnifying-glass button at every size, phones included.

**Architecture:** `HeroSearchButton` keeps only its icon form. `HeroHeader` drops the 960-point pill switch: desktop always uses today's narrow-desktop row, and the phone row gains the button before the logo.

**Tech Stack:** Flutter, Riverpod, flutter_test.

**Spec:** docs/design/specs/2026-12-07-home-banner-search-icon-design.md (issue #5475)

## Global Constraints

- Colours and sizes come from the existing constants (`pillFill`, `labelColor`, 44-point tap size); no new literals.
- The button opens global search with the caret in its field, as today.
- The tooltip names the shortcut where there is a keyboard (`shortcutLabel` returns non-null): `"<label> (<shortcut>)"`; otherwise the label alone.

## Review Focus

- A 320 phone with a long first name and 15,000 dives: no overflow with the button in the row.
- Text scale 1.6 at phone and desktop widths: no overflow.
- A wide desktop banner (1600): the stats take the freed room, nothing stretches the button.
- Screen readers hear one "search" button, not two.
- A diver with no dives: the phone row still shows the button.

---

### Task 1: Icon-only HeroSearchButton

**Files:**
- Modify: `lib/features/dashboard/presentation/widgets/hero_search_button.dart`
- Test: `test/features/dashboard/presentation/widgets/hero_search_button_test.dart`

**Interfaces:** Produces `const HeroSearchButton({super.key})` (the `compact` parameter, `pillMinWidth`, `pillMaxWidth` go); keeps `pillFill`, `labelColor`, `shortcutLabel(TargetPlatform)`.

- [ ] Step 1: Replace the pill tests with: any slot width (100 and 800) shows one `IconButton` with `Icons.search`, 44 points square; tapping it opens search with the caret pending; the tooltip is `'<label> (⌘F)'` on macOS, `'<label> (Ctrl+F)'` on Windows, the label alone on iOS (via `debugDefaultTargetPlatformOverride`, reset in tearDown); one semantics button.
- [ ] Step 2: Run the file; the tooltip and wide-slot tests fail.
- [ ] Step 3: Remove `_pill`, the `LayoutBuilder` and `compact`; build the tooltip from `shortcutLabel(defaultTargetPlatform)`.
- [ ] Step 4: Run the file; all pass.

### Task 2: Banner rows

**Files:**
- Modify: `lib/features/dashboard/presentation/widgets/hero_header.dart`
- Test: `test/features/dashboard/presentation/widgets/hero_header_layout_test.dart`

**Interfaces:** Consumes `HeroSearchButton()` from Task 1.

- [ ] Step 1: Replace the pill-specific layout tests (pill right of stats, 300 cap, startup-width pill, 320 greeting slot) with: at 1035, 1600 and 800 desktop widths the search button sits between the stats and the logo; a phone banner (500) shows one search button left of the logo; the 320 phone long-name, 15,000-dive case and text scale 1.6 at 400, 800, 1000, 1160 do not overflow and show the button; a diver with no dives on a phone shows the button.
- [ ] Step 2: Run the file; the phone tests fail.
- [ ] Step 3: Drop `_searchPillRowWidth`, `_statsMaxWidth`, `_greetingSlot` and the `LayoutBuilder`; greeting is `Expanded`; desktop adds `Expanded(flex: 2, child: _QuietStats())` then a 12 gap; every size adds `HeroSearchButton()` before the 16 gap and the logo.
- [ ] Step 4: Run the layout test, `hero_header_test.dart` and `hero_search_button_test.dart`; all pass. `dart format .`, `flutter analyze`.
- [ ] Step 5: Commit `feat(dashboard): Home banner search as an icon at every size`.
