# Training Signals Reference Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A third Training tab, Signals, showing illustrations of 25 hand, surface and light signals, each with its name, how to make it and what it means, in all 12 languages.

**Architecture:** A constant Dart catalogue lists the groups and entries; each entry's illustration is a 500 x 500 PNG asset shown with `Image.asset`. The tab joins Training's `SectionTabsHost` as `TrainingTab.signals` at `/signals`, and its body builds its own header from the host's `SectionHeaderTitle`, as the Documents tab does. No database, provider or sync change.

**Tech Stack:** Flutter, go_router, gen-l10n ARB files.

**Spec:** `docs/design/specs/2026-12-18-training-signals-reference-design.md` (issue #5864)

## Revisions during the build

The artwork approval gate (Task 2) changed the design; the spec is updated to
match and is the authority. In this plan:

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

- Colours, type, spacing and radii from `docs/developer/ui-conventions.md` APIs (`colorScheme`, `textTheme`, `Spacing.sNN`, `Radii.rNN`); no literals in widgets. The flag artwork's own fills inside its SVG are the one exception.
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

### Task 1: Catalogue and drawings

**Files:**
- Create: `lib/features/training/domain/signal_catalogue.dart`
- Create: `assets/signals/<id>.svg` for all 27 ids below
- Modify: `pubspec.yaml` (add `- assets/signals/` under `flutter: assets:`)
- Test: `test/features/training/domain/signal_catalogue_test.dart`

**Interfaces:**
- Produces:
  - `enum SignalGroup { basics, air, buddy, problems, surface, light, flags }` in this order.
  - `class SignalEntry { const SignalEntry(this.id, this.group); final String id; final SignalGroup group; bool get isFlag => group == SignalGroup.flags; String get assetPath => 'assets/signals/$id.svg'; }`
  - `const List<SignalEntry> kSignalCatalogue` in this order: basics `ok, problem, up, down, stop, slow_down, level_off`; air `low_on_air, out_of_air, share_air, check_gas`; buddy `stay_together, follow_me, look, turn_around`; problems `ear_problem, cramp, cold, dizzy`; surface `surface_ok_head, surface_ok_arms, surface_distress`; light `light_ok, light_attention, light_emergency`; flags `diver_down_flag, alpha_flag`.
  - `List<SignalEntry> signalsIn(SignalGroup group)`.

- [ ] **Step 1: Write the failing tests**

```dart
test('catalogue lists 27 entries in group order with unique ids', () {
  expect(kSignalCatalogue, hasLength(27));
  expect(kSignalCatalogue.map((e) => e.id).toSet(), hasLength(27));
  final order = kSignalCatalogue.map((e) => e.group.index).toList();
  expect(order, [...order]..sort());
  expect(signalsIn(SignalGroup.surface).map((e) => e.id),
      ['surface_ok_head', 'surface_ok_arms', 'surface_distress']);
});

test('every entry has an asset that parses and is registered', () {
  final pubspec = File('pubspec.yaml').readAsStringSync();
  expect(pubspec, contains('- assets/signals/'));
  for (final e in kSignalCatalogue) {
    final file = File(e.assetPath);
    expect(file.existsSync(), isTrue, reason: e.id);
    final svg = file.readAsStringSync();
    expect(() => ScalableImage.fromSvgString(svg), returnsNormally, reason: e.id);
    if (e.isFlag) {
      expect(svg, contains('viewBox="0 0 120 80"'), reason: e.id);
    } else {
      expect(svg, contains('viewBox="0 0 120 120"'), reason: e.id);
      expect(svg, contains('currentColor'), reason: e.id);
      expect(RegExp(r'#[0-9a-fA-F]{3,6}').hasMatch(svg), isFalse,
          reason: '${e.id} must take its colour from the theme');
    }
  }
});

test('no stray asset in assets/signals', () {
  final ids = kSignalCatalogue.map((e) => '${e.id}.svg').toSet();
  final files = Directory(p.join('assets', 'signals')).listSync()
      .map((f) => p.basename(f.path)).toSet();
  expect(files, ids);
});
```

- [ ] **Step 2: Run** `flutter test test/features/training/domain/signal_catalogue_test.dart`. Expected: FAIL, `signal_catalogue.dart` not found.
- [ ] **Step 3: Implement the catalogue** in `signal_catalogue.dart` per the Interfaces block.
- [ ] **Step 4: Draw the 27 SVGs** within the Global Constraints style. Forms (spec "Which form of each signal"): OK thumb-index ring; problem flat hand rocking (arrow); up thumb up; down thumb down; stop flat palm out; slow down flat palm down patting (arrow); level off flat palm down sweeping sideways (arrow); low on air fist on chest; out of air flat hand across throat (arrow); share air fingers to mouth; check gas two fingers to open palm; stay together two index fingers side by side; follow me pointing hand (arrow); look V fingers by eyes; turn around raised finger circling (arrow); ear problem finger to ear; cramp hand gripping and opening (arrow); cold arms crossed, hands rubbing; dizzy finger circling by temple (arrow); surface OK one fist on top of head; surface OK both arms in a ring over head; surface distress arm waving (arrow); light OK torch with circle arrow on the ground; light attention torch with one slow double-headed side-to-side arrow; light emergency torch with repeated zigzag arrow; diver-down flag red field with white diagonal stripe top-left to bottom-right; Alpha flag white hoist half, blue swallowtail fly half.
- [ ] **Step 5: Register** `- assets/signals/` in `pubspec.yaml`, then rerun the test file. Expected: PASS.
- [ ] **Step 6: Commit** `feat(training): signal catalogue and drawings` (explicit paths).

### Task 2: Contact sheet approval gate

**Files:**
- Create (scratchpad only, not committed): `contact_sheet.html`, rendering every SVG at 160 px with its id under it, once on a light card (`currentColor` near-black) and once on a dark card (`currentColor` near-white).

- [ ] **Step 1:** Build the sheet from `kSignalCatalogue` order and screenshot it in the browser pane (light and dark halves).
- [ ] **Step 2:** Send the screenshots to the maintainer and wait for approval. Do not start Task 5 before it.
- [ ] **Step 3:** Fix every drawing flagged, rerun the Task 1 test file, re-send the sheet; repeat until approved.
- [ ] **Step 4: Commit** fixes as `feat(training): revise signal drawings`.

### Task 3: Strings in every language

**Files:**
- Modify: `lib/l10n/arb/app_*.arb` (12 files), then regenerate `lib/l10n/arb/app_localizations*.dart`
- Create: `lib/features/training/presentation/signal_strings.dart`
- Test: `test/features/training/presentation/signal_strings_test.dart`

**Interfaces:**
- Consumes: `SignalEntry`, `SignalGroup`, `kSignalCatalogue` (Task 1).
- Produces:
  - `typedef SignalText = ({String name, String how, String means});`
  - `SignalText signalText(AppLocalizations l10n, SignalEntry entry)` (an exhaustive switch on `entry.id`; an unknown id throws `ArgumentError`).
  - `String signalGroupTitle(AppLocalizations l10n, SignalGroup group)`.
  - Keys: `nav_signals` ("Signals"), `training_signals_briefingNote` ("Signals vary between agencies and regions. Agree on them with your buddy at the briefing."), `training_signals_group_<basics|air|buddy|problems|surface|light|flags>` ("Basics", "Air", "Buddy and direction", "Problems", "Surface", "Light signals", "Flags"), and per entry `training_signals_<camelId>_name|_how|_means` (camelId: `lowOnAir`, `surfaceOkHead`, `diverDownFlag`, ...).
  - Flag "means" lines carry where each flag is used and end "Check local rules." Light emergency "how" leads with "Rapidly" and ends with turning the light away once your buddy looks.

- [ ] **Step 1: Write the failing test**

```dart
for (final locale in AppLocalizations.supportedLocales) {
  test('every signal has its three strings in $locale', () async {
    final l10n = await AppLocalizations.delegate.load(locale);
    for (final e in kSignalCatalogue) {
      final t = signalText(l10n, e);
      expect([t.name, t.how, t.means].every((s) => s.trim().isNotEmpty), isTrue, reason: e.id);
    }
    for (final g in SignalGroup.values) {
      expect(signalGroupTitle(l10n, g).trim(), isNotEmpty);
    }
  });
}

test('non-English locales are translated, not English fallbacks', () async {
  final en = await AppLocalizations.delegate.load(const Locale('en'));
  for (final locale in AppLocalizations.supportedLocales.where((l) => l.languageCode != 'en')) {
    final l10n = await AppLocalizations.delegate.load(locale);
    for (final e in kSignalCatalogue) {
      expect(signalText(l10n, e).how, isNot(signalText(en, e).how), reason: '$locale ${e.id}');
    }
    expect(l10n.training_signals_briefingNote, isNot(en.training_signals_briefingNote));
  }
});
```

- [ ] **Step 2: Run** the test file. Expected: FAIL to compile (`signal_strings.dart` missing).
- [ ] **Step 3: Insert the English keys** into `app_en.arb` in sorted position by anchor line, with `@` descriptions.
- [ ] **Step 4: Insert translations** into the 11 locale ARBs, anchored after an existing `nav_courses` line in each file; match each locale's existing terms for dive, buddy, air.
- [ ] **Step 5:** `flutter gen-l10n`, then `grep -A1 "get training_signals_ok_how" lib/l10n/arb/app_localizations_de.dart` shows German, and `git diff --numstat -- lib/l10n/arb/*.arb` shows the same added count and 0 removed for every file.
- [ ] **Step 6: Implement** `signal_strings.dart`; rerun the test file. Expected: PASS.
- [ ] **Step 7: Commit** `i18n(training): signal reference strings in every language`.

### Task 4: The Signals tab in Training's navigation

**Files:**
- Modify: `lib/core/router/training_locations.dart` (add `signals('/signals', 'signals')` after `courses`; update the doc comments that say "two tabs")
- Modify: `lib/features/training/presentation/pages/training_page.dart` (third label `nav_signals`; `TrainingTab.signals => SignalsReferencePage(headerTitle: headerTitle)`)
- Modify: `lib/core/router/app_router.dart` (route `/signals`, name `signals`, `pageBuilder: (_, _) => trainingHostPage(const TrainingPage(tab: TrainingTab.signals))`, beside `/courses`)
- Modify: `lib/shared/widgets/nav/nav_destinations.dart` (`TrainingTab.signals.path` in Training's `extraMatchPaths`)
- Modify: `lib/shared/widgets/feature_accent.dart` (`'signals': Icons.front_hand` in `_sharedEntrySectionIcons`)
- Modify: `lib/core/theme/feature_accent_colors.dart` (`'signals'` light and dark, a teal-cyan apart from amber certifications and indigo courses, light value at least 3:1 on surface)
- Test: `test/core/router/training_locations_test.dart`, `test/features/training/presentation/pages/training_page_test.dart`, and the existing feature accent colours test if it enumerates ids

**Interfaces:**
- Consumes: `SignalsReferencePage` (Task 5). Until Task 5 lands, `training_page.dart` builds a placeholder `SizedBox.shrink()` for the Signals arm so this task compiles alone; Task 5 replaces it.
- Produces: `TrainingTab.signals` with `path == '/signals'`, `featureId == 'signals'`.

- [ ] **Step 1: Write the failing tests**
  - `training_locations_test.dart`: add a `/signals` route to the test router; `go('/certifications')` then `go('/signals')` keeps one host State; `sectionTabForPath(TrainingTab.values, '/signals') == TrainingTab.signals`; extend the push-guard regex to `certifications|courses|signals`.
  - `training_page_test.dart`: add a `/signals` route with the stub body; test "the switch shows three labels and tapping Signals moves to /signals"; test "three labels fit on one row at 390 px in English" (`tester.getRect` of each label lies within the switch's row and no `TabBar` scroll offset beyond 0); test "switching away from Signals and back keeps its scroll" using the stub list.
  - Nav: a test that `/signals` selects the Training destination (in the existing nav selection test file found by `grep -rln "extraMatchPaths\|navSelection" test/shared/widgets/nav`).
- [ ] **Step 2: Run** those files. Expected: FAIL (`TrainingTab.signals` undefined).
- [ ] **Step 3: Implement** the modifications listed above.
- [ ] **Step 4: Run** the same files plus the accent colour test file. Expected: PASS.
- [ ] **Step 5: Commit** `feat(training): Signals tab in Training`.

### Task 5: The Signals screen

**Files:**
- Create: `lib/features/training/presentation/pages/signals_reference_page.dart`
- Create: `lib/features/training/presentation/widgets/signal_card.dart`
- Create: `lib/features/training/presentation/widgets/signal_group_grid.dart`
- Modify: `lib/features/training/presentation/pages/training_page.dart` (replace the Task 4 placeholder)
- Test: `test/features/training/presentation/pages/signals_reference_page_test.dart`, `test/features/training/presentation/widgets/signal_card_test.dart`

**Interfaces:**
- Consumes: `kSignalCatalogue`, `signalsIn`, `SignalGroup` (Task 1); `signalText`, `signalGroupTitle` (Task 3); `SectionHeaderTitle`, `SectionHeaderSlot`, `PaneHeaderBar`, `ResponsiveBreakpoints.isMasterDetail`, `SectionTitleToggle.appBarTitleSpacing`.
- Produces:
  - `SignalsReferencePage({super.key, required SectionHeaderTitle headerTitle})`. Phone: `Scaffold(appBar: headerTitle.pinAppBar(AppBar(titleSpacing: SectionTitleToggle.appBarTitleSpacing, title: headerTitle.build(context, SectionHeaderSlot.appBar, null), toolbarHeight: headerTitle.appBarHeight(context, null))))`. Desktop: a `Column` with `PaneHeaderBar(title: headerTitle.build(context, SectionHeaderSlot.pane, null), titleWidth: headerTitle.paneTitleWidth?.call(context))` over the body. Body: a `CustomScrollView` with the briefing note first, then per group a header (`Semantics(header: true)`, `textTheme.titleSmall`) and its `SignalGroupGrid`.
  - `SignalGroupGrid({required List<SignalEntry> entries})`: column count `max(2, (width / kSignalCardMaxWidth).floor())` with `kSignalCardMaxWidth = 220` (named constant, documented); builds rows of `IntrinsicHeight` + `Row(crossAxisAlignment: stretch)` of `Expanded` cards, padding the last row with empty `Expanded` slots so every card keeps one width.
  - `SignalCard({required SignalEntry entry})`: `Card` with `MergeSemantics` reading "name. how. means."; drawing `ExcludeSemantics` at a fixed square (`kSignalDrawingSize`, named constant) for hand signals and 3:2 for flags; hand drawings via `ScalableImageWidget.fromSISource(si: ScalableImageSource.fromSvg(rootBundle, entry.assetPath, currentColor: colorScheme.onSurface))`; flags without `currentColor`, in a `DecoratedBox` with a hairline `colorScheme.outlineVariant` border; text name `titleSmall`, how and means `bodySmall` with `onSurfaceVariant` for means.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('shows the briefing note first and every group in order', ...);
// note's top < first group header's top; all seven group titles found in order of their dy.
testWidgets('shows a card for every catalogue entry', ...);
// for each entry: find.text(signalText(en, e).name) findsOneWidget (scrollUntilVisible).
testWidgets('phone at text scale 2.0 and 360 px wide lays out without overflow', ...);
// tester.takeException() isNull after scrolling to the end.
testWidgets('cards in one row share a height', ...);
// German locale, 360 px: the two cards of the Basics first row have equal getSize().height.
testWidgets('desktop shows the pane header and four or more columns at 1200 px', ...);
testWidgets('dark theme passes the on-surface colour to hand drawings', ...);
// find the ScalableImageWidget for 'ok', read the source's currentColor == darkScheme.onSurface.
testWidgets('a card reads as one semantics node with name, how and means', ...);
// tester.getSemantics(find.byType(SignalCard).first) label contains all three strings.
testWidgets('flag cards draw without a theme colour', ...);
```

- [ ] **Step 2: Run** both test files. Expected: FAIL (files missing).
- [ ] **Step 3: Implement** the three widgets and wire `TrainingTab.signals` to `SignalsReferencePage`.
- [ ] **Step 4: Run** both test files plus `training_page_test.dart`. Expected: PASS.
- [ ] **Step 5:** `dart format .`, `flutter analyze` (no issues), and the architecture guard file for spacing literals by path: `flutter test test/architecture/spacing_literals_test.dart`.
- [ ] **Step 6: Commit** `feat(training): Signals reference screen`.

### Task 6: Screenshots and finish

- [ ] **Step 1:** After screenshots of the Signals tab: phone light, phone dark, desktop light, plus the Training header showing three tabs; before shots of the Training header were taken before Task 1.
- [ ] **Step 2:** `dart format .` and `flutter analyze` once more; open the PR per the build-feature skill.
