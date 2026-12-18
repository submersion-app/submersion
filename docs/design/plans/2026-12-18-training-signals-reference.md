# Training Signals Reference Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A third Training tab, Signals, showing illustrations of 25 hand, surface and light signals, each with its name, how to make it and what it means, in all 12 languages.

**Architecture:** A constant Dart catalogue lists the groups and entries; each entry's illustration is a 500 x 500 PNG asset shown with `Image.asset`. The tab joins Training's `SectionTabsHost` as `TrainingTab.signals` at `/signals`, and its body builds its own header from the host's `SectionHeaderTitle`, as the Documents tab does. No database, provider or sync change.

**Tech Stack:** Flutter, go_router, gen-l10n ARB files.

**Spec:** `docs/design/specs/2026-12-18-training-signals-reference-design.md` (issue #5864)

## Revisions during the build

The artwork approval gate (Task 2) changed the design. The spec and the tasks
below describe what shipped; this note records what changed from the first
version of this plan:

- The tab is **Reference**, not Signals (maintainer's review of the first
  build): `TrainingTab.reference` at `/reference` lists topics, and hand
  signals is the first, at `/reference/hand-signals` on a phone and beside the
  list on desktop. Task 7 below; Tasks 4 and 5 keep their original wording.
- No flags: `SignalGroup.flags`, `isFlag`, the two flag entries, flag strings
  and flag tests are gone. The catalogue has 25 entries in six groups.
- Illustrations are PNGs (`assets/signals/<id>.png`, 500 x 500), not themed
  SVGs: 20 from the Wikimedia Commons RSTC set (CC BY-SA 3.0), `dizzy`
  adapted from it, `follow_me` and the three light signals drawn to match.
  Task 1's test checks each PNG is square, registered and credited instead of
  parsing SVG.
- New: `assets/licenses/signal_illustrations.txt` and
  `SignalIllustrationAttribution` (licence page), and a credit line under the
  list (string `training_signals_credit`).
- Task 5's card shows the PNG with `Image.asset` at a fixed square size; the
  dark-theme `currentColor` test and the flag-card test are dropped.

## Global Constraints

- Colours, type, spacing and radii from `docs/developer/ui-conventions.md` APIs (`colorScheme`, `textTheme`, `Spacing.sNN`, `Radii.rNN`); no literals in widgets.
- Every new string in `app_en.arb` and translated in all 11 other ARBs (ar, de, es, fr, he, hu, it, ja, nl, pt, zh), inserted by anchor line, never by JSON round trip; `flutter gen-l10n` runs only after every locale has its translations.
- Files at most 800 lines; imports grouped dart, flutter, packages, local.
- Illustrations: see Revisions above; no agency artwork.
- Run only the test files this plan creates or changes, by path.

## Review Focus

- Largest text scale (the app clamps at 2.0) at 360 px phone width: cards must grow, never overflow. Owned by Task 5.
- A long translation (German, Hungarian) in a "how" line: rows share the tallest card's height, so no card in a row is cut. Owned by Task 5.
- An illustration that fails to load would leave an empty slot; the card keeps its square slot so the layout does not jump. Owned by Task 5.
- Switching tabs away from Signals and back keeps the scroll position (the host's per-tab key). Owned by Task 4.
- A non-square or unregistered PNG would be squashed or missing. Owned by Task 1 (every asset is checked in a test).

---

### Task 1: Catalogue, illustrations and credits

**Files:**
- Create: `lib/features/training/domain/signal_catalogue.dart`
- Create: `assets/signals/<id>.png` for the 25 ids below; `assets/licenses/signal_illustrations.txt`
- Create: `lib/features/training/presentation/signal_illustration_attribution.dart`
- Modify: `pubspec.yaml` (`- assets/signals/`), `lib/core/bootstrap/bootstrap_shared.dart` (register the credits)
- Test: `test/features/training/domain/signal_catalogue_test.dart`, `test/features/training/presentation/signal_illustration_attribution_test.dart`

**Interfaces:**
- Produces:
  - `enum SignalGroup { basics, air, buddy, problems, surface, light }` in this order.
  - `class SignalEntry { const SignalEntry(this.id, this.group); final String id; final SignalGroup group; String get assetPath => 'assets/signals/$id.png'; }`
  - `const List<SignalEntry> kSignalCatalogue` in this order: basics `ok, problem, up, down, stop, slow_down, level_off`; air `low_on_air, out_of_air, share_air, check_gas`; buddy `stay_together, follow_me, look, turn_around`; problems `ear_problem, cramp, cold, dizzy`; surface `surface_ok_head, surface_ok_arms, surface_distress`; light `light_ok, light_attention, light_emergency`.
  - `List<SignalEntry> signalsIn(SignalGroup group)`.
  - `SignalIllustrationAttribution.registerLicense()` and `packageName`, as `AgencyLogoAttribution` does.

- [x] **Tests:** 25 unique ids in group order; every group non-empty; every entry's PNG exists, is registered and square, at least 400 px; no stray file in `assets/signals`; the credits file names every PNG and CC BY-SA 3.0; the licence page carries the credits.
- [x] **Implement** the catalogue, copy in the approved PNGs (500 x 500, colour-quantised), write the credits file (source, author, licence and change for each image) and register it.
- [x] **Commit** `feat(training): signal catalogue and credited illustrations`.

### Task 2: Artwork approval gate

- [x] Contact sheets sent to the maintainer and corrected until approved. Code-drawn SVGs and emoji composites were rejected; the Wikimedia Commons RSTC set was chosen, with `dizzy` adapted from it and `follow_me` and the three light signals (dive light only, no hand) drawn to match.

### Task 3: Strings in every language

**Files:**
- Modify: `lib/l10n/arb/app_*.arb` (12 files), then regenerate `lib/l10n/arb/app_localizations*.dart`
- Create: `lib/features/training/presentation/signal_strings.dart`
- Test: `test/features/training/presentation/signal_strings_test.dart`

**Interfaces:**
- Consumes: `SignalEntry`, `SignalGroup`, `kSignalCatalogue` (Task 1).
- Produces:
  - `typedef SignalText = ({String name, String how, String means});`
  - `SignalText signalText(AppLocalizations l10n, SignalEntry entry)` (a switch on `entry.id`; an unknown id throws `ArgumentError`).
  - `String signalGroupTitle(AppLocalizations l10n, SignalGroup group)`.
  - Keys: `nav_signals`, `training_signals_briefingNote`, `training_signals_credit`, `training_signals_group_<basics|air|buddy|problems|surface|light>`, and per entry `training_signals_<camelId>_name|_how|_means`. Every "how" line follows the RSTC form its illustration shows.

- [x] **Tests:** every entry and group has words in every locale; no locale falls back to English; the English lines match the RSTC signals.
- [x] **Insert** the English keys and the 11 translations by anchor line after `nav_courses`; `flutter gen-l10n` last.
- [x] **Commit** `i18n(training): signal reference strings in every language`.

### Task 4: The Signals tab in Training's navigation

**Files:**
- Modify: `lib/core/router/training_locations.dart` (`signals('/signals', 'signals')`), `lib/core/router/app_router.dart` (route `/signals`), `lib/features/training/presentation/pages/training_page.dart` (third label and body), `lib/shared/widgets/nav/nav_destinations.dart` (`/signals` in Training's `extraMatchPaths`), `lib/shared/widgets/feature_accent.dart` (`'signals': Icons.front_hand`), `lib/core/theme/feature_accent_colors.dart` (teal `signals`, light and dark)
- Test: `test/core/router/training_locations_test.dart`, `test/features/training/presentation/pages/training_page_test.dart`, `test/shared/widgets/nav/nav_destinations_test.dart`, `test/shared/widgets/feature_accent_test.dart`, `test/core/theme/feature_accent_colors_test.dart`

- [x] **Tests:** `/signals` keeps the host; the switch names three tabs and Signals has an address; Signals keeps its scroll; `/signals` selects Training; Signals has a header icon; every section tab has an accent in both palettes. The Training page harness is pinned to English and defaults to 700 px wide (the test font makes three names overflow narrower), with the bar-height test at 400 px.
- [x] **Commit** `feat(training): Signals tab in Training`.

### Task 5: The Signals screen

**Files:**
- Create: `lib/features/training/presentation/pages/signals_reference_page.dart`, `lib/features/training/presentation/widgets/signal_card.dart`, `lib/features/training/presentation/widgets/signal_group_grid.dart`
- Test: `test/features/training/presentation/pages/signals_reference_page_test.dart`

**Interfaces:**
- `SignalsReferencePage({required SectionHeaderTitle headerTitle})`: phone, a pinned `AppBar` with the switch; desktop (`ResponsiveBreakpoints.isMasterDetail`), a `PaneHeaderBar` over the list. The list: briefing note, each group's heading (`Semantics(header: true)`) and grid, then the credit line.
- `SignalGroupGrid({required List<SignalEntry> entries})`: `max(2, (width / kSignalCardMaxWidth).ceil())` columns with `kSignalCardMaxWidth = 220`, so no card is wider than 220; rows of `IntrinsicHeight` + `Row(stretch)`, the last row padded with empty slots.
- `SignalCard({required SignalEntry entry})`: `MergeSemantics` card; a square `Image.asset` (`ExcludeSemantics`, an `errorBuilder` that keeps the square), then name (`titleSmall`), how and means (`bodySmall`, means in `onSurfaceVariant`).

- [x] **Tests:** the note first and every group in order; every card with its words; the credit last; no overflow at text scale 2 on a 360 px phone; rows share a height with German text; no card over 220 px on a 680 px window; four or more cards a row on desktop with the pane header; a card reads as one node.
- [x] **Commit** `feat(training): Signals reference screen`.

### Task 6: Screenshots and finish

- [x] Before and after shots of the Training header (phone light and dark, desktop) and after shots of the Signals tab, rendered with real fonts; PR opened with them attached.

### Task 7: Reference tab with topics

**Files:**
- Create: `lib/features/training/presentation/reference_topics.dart` (`ReferenceTopic`, its words, page and `referenceTopicRoute()`), `lib/features/training/presentation/pages/reference_page.dart`, `lib/features/training/presentation/widgets/reference_topic_list.dart`
- Move: `signals_reference_page.dart` to `hand_signals_page.dart` (`HandSignalsPage({bool embedded})`), and its test
- Modify: tab, route, nav, icon (`Icons.menu_book`), accent and strings (`nav_reference`, `training_reference_handSignals_title|_subtitle`, `training_reference_pickTopic`)
- Test: `test/features/training/presentation/pages/reference_page_test.dart`

- [x] **Tests:** every topic has an address under the tab; phone lists every topic and opens one on its own page, Back returns; no overflow at text scale 2; desktop shows the list and the first topic side by side; a topic address opens the split on it; an unknown topic returns to the list. The renamed tab tests, strings in every locale.
- [x] **Commit** `feat(training): Reference tab with hand signals as its first topic`.
