# Connections task-first controls Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (this feature is built natively, in session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Reorder the Connections View tab into "What to show" then a collapsed "Appearance", reword the jargon labels, open the phone sheet at 38%, and tidy the app bar.

**Architecture:** Presentation-only change in `lib/features/connections/presentation/`, plus one persisted field on `ConnectionsDisplay`. `ViewTab` becomes a composition of two new section widgets; the existing controls move inside them unchanged. Strings change in all twelve ARB files and the generated localizations are regenerated.

**Tech Stack:** Flutter, Riverpod (`StateNotifier` display provider persisted to SharedPreferences), ARB l10n with `flutter gen-l10n`.

**Spec:** `docs/design/specs/2026-12-05-connections-task-first-controls-design.md` (issue #5395)

## Global Constraints

- Twelve locales: ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh. Every new or changed string is translated in each; no English left in a non-English ARB.
- ARB files are feature-grouped: insert each new key next to a neighbouring `connections_` key in the same group, in every file.
- Arabic plurals carry `=1`, `two`, `few`, `many` and `other` branches, as the locale's other plurals do (guarded by `test/l10n/arabic_plural_categories_test.dart`); in French and Portuguese an `=1{}` branch prints `{count}`, never a literal digit, because that branch also covers zero there.
- `info_*_body` strings stay at two sentences or fewer in every locale.
- No em-dash or en-dash punctuation in any string or comment.
- UI colours, type and spacing from `docs/developer/ui-conventions.md`; no literals.
- New widgets go in their own files under `lib/features/connections/presentation/panel/`; every file stays under 800 lines.
- Run only the test files a task names, by path. Never a folder.

## Review Focus

1. Desktop with Color by set to Groups and Appearance closed: the group key must still show (the wide layout has no canvas legend). Pinned in Task 4.
2. A display JSON written by an older build (no `appearanceOpen`) must load with Appearance closed and every other field intact. Pinned in Task 1.
3. Switching to a table view (Pairs, Entities, Matrix) hides Appearance and its key; switching back to Graph restores it in the state it was left. Pinned in Task 4.
4. A long view name in the labelled app bar button at 360 px width in German must not overflow; the title gives way. Pinned in Task 5.
5. Selecting a node with the phone sheet at 38% still raises it to 50%. Pinned in Task 5.

---

### Task 1: Remember whether Appearance is open

**Files:**
- Modify: `lib/features/connections/domain/views/connections_display.dart`
- Test: `test/features/connections/domain/views/connections_display_test.dart`

**Interfaces:**
- Produces: `ConnectionsDisplay.appearanceOpen` (`bool`, default `false`), `copyWith({bool? appearanceOpen})`, JSON key `'appearanceOpen'`, included in `props`.

- [ ] **Step 1: Write the failing tests** in `connections_display_test.dart`:
  - `'appearanceOpen defaults to false and round-trips'`: `ConnectionsDisplay.initial.appearanceOpen` is false; `fromJson(jsonDecode(jsonEncode(initial.copyWith(appearanceOpen: true).toJson())))` equals `initial.copyWith(appearanceOpen: true)`.
  - `'stored JSON without appearanceOpen loads closed and keeps the rest'`: `fromJson({'labels': 'all', 'spacing': 1.4})` has `appearanceOpen == false`, `labels == LabelMode.all`, `spacing == 1.4`.
  - `'a non-bool appearanceOpen falls back to closed'`: `fromJson({'appearanceOpen': 'yes'}).appearanceOpen` is false.
- [ ] **Step 2: Run** `flutter test test/features/connections/domain/views/connections_display_test.dart`. Expected: FAIL (no `appearanceOpen`).
- [ ] **Step 3: Add the field** to the constructor, `copyWith`, `toJson`, `fromJson` (same `is bool` fallback as `hideUnconnected`) and `props`.
- [ ] **Step 4: Run** the same file. Expected: PASS.
- [ ] **Step 5: Commit** `feat(connections): remember whether Appearance is open`.

### Task 2: Strings in all twelve languages

**Files:**
- Modify: `lib/l10n/arb/app_{ar,de,en,es,fr,he,hu,it,ja,nl,pt,zh}.arb`
- Regenerate: `lib/l10n/arb/app_localizations*.dart` (`flutter gen-l10n`)
- Test: `test/l10n/arb_parity_test.dart`, `test/l10n/arabic_plural_categories_test.dart`, `test/l10n/arb_no_duplicate_keys_test.dart`, `test/l10n/arb_diacritics_test.dart`

**Interfaces:**
- Produces these getters (English values; other locales translated in the same voice as their existing `connections_` strings):

| Key | English |
| --- | --- |
| `connections_mode_map` (reworded) | `Everything` |
| `connections_mode_around` (reworded) | `Around one` |
| `connections_mode_mapHint` (new) | `Ready-made maps of how your buddies, sites, trips and gear connect.` |
| `connections_mode_aroundHint` (new) | `Centre the map on one buddy, site, trip or anything else.` |
| `connections_whatToShow_title` (new) | `What to show` |
| `connections_around_hops` (reworded) | `Reach` |
| `connections_reach_direct` (new) | `Direct` |
| `connections_reach_steps` (new, plural `count`) | `{count, plural, =1{{count} step} other{{count} steps}}` |
| `connections_editor_buildTitle` (new) | `Build your own` |
| `connections_editor_kinds` (reworded) | `Show` |
| `connections_editor_links` (reworded) | `Connect` |
| `connections_editor_minShared` (reworded, plural) | `{count, plural, =1{Only where they share at least {count} dive} other{Only where they share at least {count} dives}}` |
| `connections_appearance_title` (new) | `Appearance` |
| `connections_appearance_subtitle` (new) | `Color, layout, labels, lines` |
| `connections_presetInfo_circle` (new) | `Buddies who dived together.` |
| `connections_presetInfo_where` | `Your buddies and the sites you dived together.` |
| `connections_presetInfo_trips` | `Your buddies and the trips you took together.` |
| `connections_presetInfo_life` | `Sites and the marine life you saw there.` |
| `connections_presetInfo_gear` | `Gear you used on the same dives.` |
| `connections_presetInfo_centers` | `Dive centers and the buddies you dived with there.` |
| `connections_presetInfo_travel` | `Buddies, trips and sites, all linked.` |
| `connections_presetInfo_reef` | `Sites, marine life and the kinds of dive you did there.` |
| `connections_presetInfo_gearRoad` | `Gear, the trips it went on and the centers you dived with.` |
| `info_term_hops_label` (reworded) | `Reach` |
| `info_term_hops_body` (reworded, two sentences at most) | `How far the map reaches from its centre. Direct shows what shares a dive with it; 2 steps adds what shares a dive with those.` |

- Not removed here: `connections_tooltip_showWholeWeb`, `connections_presets_title` and `connections_display_title` are still used until Tasks 3 to 5 drop them; Task 5, Step 5 removes them.
- Keep `connections_editor_title` ("Custom map"): the canvas caption and share caption still use it.

- [ ] **Step 1: Edit `app_en.arb`** with the table's values and `@` metadata (placeholders `count` as `int` for the two plurals), inserted beside their `connections_` neighbours.
- [ ] **Step 2: Edit the eleven other ARBs** with translations, same positions. Arabic plurals get all six categories.
- [ ] **Step 3: Run** `flutter gen-l10n`. Expected: no warnings about untranslated messages.
- [ ] **Step 4: Run** the four `test/l10n/*` files named above. Expected: PASS.
- [ ] **Step 5: Run** `flutter analyze lib/l10n`. Expected: no issues.
- [ ] **Step 6: Commit** `feat(connections): plainer control labels in every language`.

### Task 3: What to show

**Files:**
- Create: `lib/features/connections/presentation/panel/what_to_show_section.dart`
- Modify: `panel/mode_switch.dart` (Everything first), `panel/around_controls.dart` (Reach labels), `panel/map_editor.dart` (title and labels), `panel/preset_grid.dart` (drop the "Presets" label; add `presetDescription`)
- Test: create `test/features/connections/presentation/panel/what_to_show_section_test.dart`; update `test/features/connections/presentation/panel/view_controls_test.dart` and `test/features/connections/presentation/panel/around_and_summary_test.dart`

**Interfaces:**
- Consumes: Task 2 getters.
- Produces: `class WhatToShowSection extends ConsumerWidget { const WhatToShowSection({super.key, required ConnectionGraph graph}); }` keyed `ValueKey('what-to-show')`: heading, `ModeSwitch`, the mode hint, then `PresetGrid` + `MapEditor` (Everything) or `AroundControls(graph:)` (Around one).
- Produces: `String? presetDescription(AppLocalizations l10n, String? presetId)` in `preset_grid.dart`, null for an unknown or null id. `PresetGrid` shows it under the grid (key `ValueKey('preset-description')`) only when `view.presetId` is non-null.

- [ ] **Step 1: Write failing tests** in `what_to_show_section_test.dart` (harness: copy `_pump` from `view_controls_test.dart`):
  - `'Everything comes first and is selected on a fresh view'`: the first `ButtonSegment` label is `Everything`; hint `Ready-made maps of how your buddies, sites, trips and gear connect.` shows.
  - `'Around one shows search first, Reach and its hint'`: after tapping `Around one`, the hint `Centre the map on one buddy, site, trip or anything else.` shows, the search field's top is above `Reach`'s top (`tester.getTopLeft`), and segments read `Direct`, `2 steps`, `3 steps`; tapping `2 steps` sets `hops == 2`.
  - `'the selected preset is described'`: on the initial view `Your buddies and the sites you dived together.` shows; after tapping the `Dive circle` card `Buddies who dived together.` shows; after applying the saved map, `ValueKey('preset-description')` is absent.
  - `'Build your own uses the plain labels'`: tapping `Build your own` reveals `Show`, `Connect` and, after setting the minimum to 4, `Only where they share at least 4 dives`.
- [ ] **Step 2: Update** `view_controls_test.dart` (lines 118, 165, 191: `Around one entity` to `Around one`, `Custom map` to `Build your own`, `At least 4 shared dives` to `Only where they share at least 4 dives`) and `around_and_summary_test.dart:111` (`Custom map` to `Build your own` if it reads the editor title; leave it if it reads the caption).
- [ ] **Step 3: Run** the three test files. Expected: FAIL on the new labels and missing section.
- [ ] **Step 4: Implement** the section and the four edits. `AroundControls` keeps every control; only the hops labels change (`l10n.connections_reach_direct`, `l10n.connections_reach_steps(2)`, `(3)`).
- [ ] **Step 5: Run** the three files. Expected: PASS.
- [ ] **Step 6: Commit** `feat(connections): put what the map shows first`.

### Task 4: Appearance and the new View tab

**Files:**
- Create: `lib/features/connections/presentation/panel/appearance_section.dart`
- Modify: `panel/view_tab.dart` (compose the sections), `panel/display_section.dart` (drop its `InfoTitleRow` title), `info/connections_info.dart` (title from `connections_appearance_title`)
- Test: create `test/features/connections/presentation/panel/appearance_section_test.dart`; update `test/features/connections/presentation/panel/display_section_test.dart` (move its info-button test to the new file)

**Interfaces:**
- Consumes: `ConnectionsDisplay.appearanceOpen` (Task 1), `WhatToShowSection` (Task 3).
- Produces: `class AppearanceSection extends ConsumerWidget { const AppearanceSection({super.key, this.groupCount = 0}); }` keyed `ValueKey('appearance')`. A header row (title, subtitle when closed, `InfoButton` with `connectionsInfo(...)`, chevron) toggles `appearanceOpen` through `connectionsDisplayProvider.notifier.update`. Open: `HighlightModeControl(groupCount:)` then `DisplaySection()`. Closed and highlight not `byKind`: `HighlightKey(mode:, groupCount:)` under the row.
- `ViewTab` order: `WhatToShowSection`, divider, `AppearanceSection` (only when the display view is `graph`), then the existing summary block.

- [ ] **Step 1: Write failing tests** in `appearance_section_test.dart`:
  - `'closed by default with its subtitle'`: `Appearance` and `Color, layout, labels, lines` show; `Color by` and `Layout` do not.
  - `'tapping opens it and the choice is remembered'`: tap the header; `Color by` and `Layout` show; `container.read(connectionsDisplayProvider).appearanceOpen` is true; the SharedPreferences value under `kConnectionsDisplayKey` decodes with `appearanceOpen: true`.
  - `'the group key stays visible while closed'`: with `highlight: HighlightMode.groups` in the view and Appearance closed, `find.byType(HighlightKey)` finds one.
  - `'no key while closed in Kind mode'`: `find.byType(HighlightKey)` finds nothing.
  - `'the info button explains the panel'`: tapping the `InfoButton` shows text containing `Weighted links` (moved from `display_section_test.dart`).
  - In a `ViewTab` test in the same file, `'Appearance is hidden in table views and comes back as it was'`: open it, set `view: ConnectionsViewKind.pairs`, `find.byKey(ValueKey('appearance'))` finds nothing; set back to graph, `Color by` shows.
  - `'What to show sits above Appearance'`: `getTopLeft(what-to-show).dy < getTopLeft(appearance).dy`.
- [ ] **Step 2: Run** `appearance_section_test.dart` and `display_section_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** `AppearanceSection`, recompose `ViewTab`, remove the title row from `DisplaySection`, point `connectionsInfo` at the new title.
- [ ] **Step 4: Run** both files plus `test/features/connections/presentation/panel/highlight_mode_control_test.dart`, `test/features/connections/presentation/panel/connections_panel_test.dart` and `test/features/connections/presentation/info/connections_info_test.dart`. Expected: PASS (update `connections_info_test.dart` if it pins the old title).
- [ ] **Step 5: Commit** `feat(connections): fold drawing settings into Appearance`.

### Task 5: Page and app bar

**Files:**
- Modify: `lib/features/connections/presentation/pages/connections_page.dart` (sheet sizes, drop the whole-web button, title ellipsis), `lib/features/connections/presentation/views/view_mode_button.dart` (labelled)
- Test: `test/features/connections/presentation/pages/connections_page_test.dart`, `test/features/connections/presentation/views/view_mode_button_test.dart`

**Interfaces:**
- `_sheetInitial = 0.38`; `snapSizes: const [0.22, _sheetInitial, 0.5]`; `minChildSize` 0.12 and `maxChildSize` 0.85 unchanged.
- `ViewModeButton` keeps `ValueKey('connections-view-button')`, its tooltip and its menu; its `child` is a row of the current view's icon, `labelFor(l10n, view)` (`maxLines: 1`, ellipsis) and `Icons.arrow_drop_down`.

- [ ] **Step 1: Write failing tests:**
  - `view_mode_button_test.dart` `'the button names the current view'`: `Graph` shows inside the button; after choosing `Pairs`, `Pairs` shows.
  - `connections_page_test.dart` `'phone sheet opens at 38%'`: at `_phone` size, `tester.getTopLeft(find.byKey(ValueKey('connections-panel'))).dy` is within 2 px of `appBarBottom + 0.62 * bodyHeight` (read both from `tester.getRect`).
  - `'selecting a node still raises the sheet to half'`: select a node via the selection provider; after settling, the panel's top is at `0.5 * bodyHeight` below the app bar (within 2 px).
  - `'Around mode has no show-whole-web button'`: pump with `?mode=around&focus=buddy:jane`; `find.byIcon(Icons.zoom_out_map)` finds nothing.
  - `'German view label fits at 360 px'`: pump at `Size(360, 800)` with `Locale('de')` and the entities view; `tester.takeException()` is null.
  - Update line 126 `Whole map` to `Everything`.
- [ ] **Step 2: Run** both files. Expected: FAIL.
- [ ] **Step 3: Implement** the page and button changes.
- [ ] **Step 4: Run** both files. Expected: PASS.
- [ ] **Step 5: Remove the retired keys** (`connections_tooltip_showWholeWeb`, `connections_presets_title`, `connections_display_title`) from all twelve ARBs, after `grep -rnw` shows no Dart use, then `flutter gen-l10n` and rerun `test/l10n/arb_parity_test.dart`.
- [ ] **Step 6: Run** `dart format .` and `flutter analyze`. Expected: no issues.
- [ ] **Step 7: Commit** `feat(connections): open the sheet taller and label the view menu`.
