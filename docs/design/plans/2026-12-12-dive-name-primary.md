# Dive Name as the Primary Title Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (native execution, chosen by the build-feature workflow). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A named dive shows its name as the card title with its site on the line below, on every dive card, the dashboard labels and the screen-reader label.

**Architecture:** One pure helper decides the title and the optional site line from the title slot field, the dive's effective name and its site name. `DiveListTile` (detailed, dense) and `CompactDiveListTile` call it, so every surface built on `DiveListItem` follows. Dashboard panels switch their one-line label to name first. No stored data or settings change.

**Tech Stack:** Flutter, Riverpod, flutter_test, ARB l10n (12 locales).

**Spec:** `docs/design/specs/2026-12-12-dive-name-primary-design.md`

## Global Constraints

- Use `effectiveName` (trimmed, blank means none), never raw `name`.
- Unnamed dives render exactly as today, in every view mode.
- Applies only when the title slot is `DiveField.siteName` or `DiveField.diveName`; any other title field renders as today.
- No settings migration, no new `DiveField`, table view unchanged.
- Colours, type and spacing come from the APIs in `docs/developer/ui-conventions.md`; the site line uses the tile's existing `secondaryTextColor`.
- New ARB keys go in every locale, translated, placed beside their group's neighbouring key.

## Review Focus

- A very long name (60+ characters) on the compact card at phone width: the title wraps or ellipsizes without overflowing into the date column.
- A named dive with no site: title is the name, no empty site line, no "Unknown Site".
- A whitespace-only name: card is identical to an unnamed dive.
- Compact card flag: the flag leaves the title and sits before the site line; a site with no country draws no flag.
- A planned or draft dive with a name: the unfilled chip still sits on the title row.

---

### Task 0: Before screenshots (throwaway, never committed)

**Files:**
- Create: `test/_pr_shots/dive_name_cards_test.dart` (deleted before any push)

- [ ] **Step 1:** Write a golden test that loads the SDK material fonts (`bin/cache/artifacts/material_fonts`, Roboto family plus MaterialIcons) with `FontLoader`, renders `DiveListItem` for a named dive ("Deep Dive #3" at "San Francisco Wall", Mexico) and an unnamed one, in compact and detailed modes, light and dark, at 1280x900 and 430x900 logical (devicePixelRatio 2). Golden names carry `String.fromEnvironment('STAGE')`.
- [ ] **Step 2:** Run `flutter test test/_pr_shots/dive_name_cards_test.dart --update-goldens --dart-define=STAGE=before` and copy the PNGs to the scratchpad as `<nn>-<screen>-before[-dark][-phone].png`.

### Task 1: Title helper

**Files:**
- Create: `lib/features/dive_log/presentation/formatters/dive_card_title.dart`
- Test: `test/features/dive_log/presentation/formatters/dive_card_title_test.dart`

**Interfaces:**
- Produces: `NamedDiveTitle? namedDiveTitle({required DiveField titleField, String? effectiveName, String? siteName})` and `class NamedDiveTitle { final String name; final String? site; }` (const constructor, Equatable or `==` on both fields).

- [ ] **Step 1: Write the failing tests**
  - `siteName` slot, name "Deep Dive #3", site "San Francisco Wall" gives `NamedDiveTitle(name: 'Deep Dive #3', site: 'San Francisco Wall')`.
  - `diveName` slot gives the same result.
  - `effectiveName: null` gives `null`.
  - `titleField: DiveField.diveTypeName` with a name gives `null`.
  - site `null` or `'  '` gives `site: null`.
- [ ] **Step 2:** Run `flutter test test/features/dive_log/presentation/formatters/dive_card_title_test.dart`; expect a compile failure.
- [ ] **Step 3:** Implement. Site is trimmed; empty becomes null.
- [ ] **Step 4:** Run again; expect PASS.

### Task 2: Screen-reader label names the dive

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/unfilled_dive_chip.dart` (`diveTileSemanticsLabel`)
- Modify: all 12 `lib/l10n/arb/app_*.arb` (new key beside `diveLog_listPage_siteWithCountry`), then regenerate l10n
- Test: `test/features/dive_log/presentation/widgets/dive_tile_semantics_label_test.dart`

**Interfaces:**
- Produces: `diveTileSemanticsLabel(context, state, diveNumber, siteName, {String? country, String? diveName})`.
- New key `diveLog_listPage_semanticsNamedDive`: en `"{diveName}, {label}"`, placeholders `diveName`, `label` (String), where `label` is today's whole label. The name is heard first and the existing dive, planned and draft wordings stay untouched. Each locale keeps its own separator (Arabic uses the Arabic comma, as in `siteWithCountry`).

- [ ] **Step 1: Write the failing tests** (pump a `Builder` under `testApp` to get a context)
  - `diveName: 'Deep Dive #3'`, site "San Francisco Wall", no state: `'Deep Dive #3, Dive 29 at San Francisco Wall'`.
  - with country "Mexico": `'Deep Dive #3, Dive 29 at San Francisco Wall, Mexico'`.
  - planned state with a name: `'Deep Dive #3, Planned dive at San Francisco Wall'`.
  - `diveName: null`: unchanged from today.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement: compute today's label, then wrap it with `semanticsNamedDive(diveName, label)` when a name is given. Add the key to every ARB beside `diveLog_listPage_siteWithCountry`, run `flutter gen-l10n`.
- [ ] **Step 4:** Run; expect PASS.

### Task 3: Detailed and dense card (`DiveListTile`)

**Files:**
- Modify: `lib/features/dive_log/presentation/pages/dive_list_page.dart` (`buildTitleText`, the title column, the `Semantics` label call)
- Test: `test/features/dive_log/presentation/pages/dive_list_tile_slots_test.dart` (extend, its `buildTile` harness)

**Interfaces:**
- Consumes: `namedDiveTitle` (Task 1), `diveTileSemanticsLabel(..., diveName:)` (Task 2).

- [ ] **Step 1: Write the failing tests**
  - default config, summary name "Deep Dive #3", site "Reef": finds text `'Deep Dive #3'` and `'Reef'`, and the name's top is above the site's (`tester.getTopLeft`).
  - default config, name `'   '`: finds exactly one `'Reef'` text and no second line.
  - default config, name set, site null: finds `'Deep Dive #3'`, finds no `'Unknown Site'`.
  - title slot `diveTypeName` with a name: title is the type label, no `'Reef'` line added.
  - semantics label of the named tile starts with `'Deep Dive #3, '`.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement: compute `namedDiveTitle(titleField: titleField, effectiveName: summary?.effectiveName, siteName: siteName)` once. When non-null, the title text is its `name`, and a `Text(site)` in `bodyMedium` with `secondaryTextColor`, ellipsized to one line, sits directly under the title row, above the location line. Pass `diveName` to the semantics label when the helper returned a value.
- [ ] **Step 4:** Run the file plus `widgets/dive_tile_title_wrap_test.dart`; expect PASS.

### Task 4: Compact card (`CompactDiveListTile`)

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/compact_dive_list_tile.dart` (`_buildTitleText`, the flag logic near `titleNamesSite`, the title row, the semantics call)
- Test: `test/features/dive_log/presentation/widgets/compact_dive_list_tile_test.dart` (extend)

**Interfaces:**
- Consumes: Task 1 and Task 2.

- [ ] **Step 1: Write the failing tests**
  - named dive with site: name above site, both found.
  - named dive with site and country code "MX": the flag widget is a descendant of the site line's row, not the title row.
  - unnamed dive: layout and flag position unchanged (existing tests stay green).
  - named dive, site null: name only, no site line.
  - a 70-character name at 375 px width renders with no overflow exception.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement: same helper call (`summary?.effectiveName`); when non-null, title is the name and a site line (flag plus site, `bodySmall`, `secondaryTextColor`, one line, ellipsized) goes between the title row and the stats row. `titleNamesSite` becomes false for a named dive so the title draws no flag. Pass `diveName` to the semantics label.
- [ ] **Step 4:** Run the file plus `compact_dive_list_tile_full_dive_test.dart`; expect PASS.

### Task 5: Dashboard labels name first

**Files:**
- Modify: `lib/features/dashboard/presentation/panels/latest_profile_panel.dart:34`, `latest_vs_average_panel.dart:110`, `conditional_panels.dart:87`
- Test: `test/features/dashboard/presentation/panels/logbook_panels_test.dart`, `conditional_panel_rows_test.dart` (extend)

- [ ] **Step 1: Write the failing tests:** a latest dive named "Deep Dive #3" at "Reef" shows `'Deep Dive #3'` in the latest profile trailing text and the latest vs average trailing text, and the on this day entry; a dive named `'  '` at "Reef" shows `'Reef'`.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Replace `dive.site?.name ?? dive.name` with `dive.effectiveName ?? dive.site?.name` in all three, updating the comments that say "its site, or its own name".
- [ ] **Step 4:** Run; expect PASS.

### Task 6: Finish

- [ ] **Step 1:** `dart format .`, `flutter analyze`, and only the test files changed above, by path.
- [ ] **Step 2:** After screenshots: re-run Task 0's test with `STAGE=after`, copy to the scratchpad, then delete `test/_pr_shots/`.
- [ ] **Step 3:** Commit `feat(dive-log): show a dive's name above its site on dive cards` with explicit paths.
