# Media overlay: every cylinder, smaller face: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, in this session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The media viewer's dive computer face shows every cylinder with
pressure data in a labelled row, and the whole face is smaller, never wraps a
value, and renders the same on every platform.

**Architecture:** `PerdixFaceResolver` gains a per-cylinder reading list
(semantic: kind, gas, duplicate number, pressure, active flag), computed from
the pressure series it already receives. `PerdixFace` turns that into a
CYLINDERS row with localized labels, and its layout constants change for the
smaller, gapped, unit-split, tabular-figure face.

**Tech Stack:** Flutter, flutter_test, gen-l10n ARB files.

**Spec:** `docs/design/specs/2026-11-29-media-overlay-all-cylinders-design.md`

## Global Constraints

- Cylinder row appears only when 2 or more cylinders have at least one
  pressure reading in the dive; otherwise the single cell stays, labelled CYL.
- Labels: Sidemount Left / Right roles read LEFT / RIGHT; CCR oxygen supply /
  diluent read O2 / DIL; others read their gas (`GasMix.name`). Same label
  twice: number after it, in tank order (`EAN50 1`, `EAN50 2`).
- Breathed cylinder: label inverted (cyan `perdixCyan` fill, black text), value
  full white; others' values dimmed. None known: nothing marked, all white.
- Face width 248 (was 300); large values 22 (was 28); small values 13 (was
  15); 8 px gap between columns (`Spacing.s8`); values single-line, scale down
  to fit.
- Units drawn at about half the number's size; the plain text of a value stays
  exactly what the unit formatter returns (`18.4m`, `142 bar`).
- App font with `FontFeature.tabularFigures()`; no `'monospace'`.
- Faint hairline border round the panel and above CYLINDERS.
- New strings translated into every ARB; `flutter gen-l10n` runs last.
- Padding and gaps from `Spacing`, radii from `Radii`; off-scale sizes are
  named constants with a doc comment. No em dashes anywhere.

## Review Focus

1. A cylinder with no reading at the current second keeps its cell, showing
   `--`, and the row does not reflow (test in Task 1 and Task 4).
2. A pressure series whose tank id matches no `DiveTank` gets a CYL label and
   sorts last (test in Task 1).
3. Two sidemount cylinders both logged as back gas with the same EAN32 read
   `EAN32 1` / `EAN32 2`, not two identical labels (test in Task 1).
4. Long values (deep imperial deco: `201.1ft`, `105:30`, `3050 psi` in a
   cylinder cell) render on one line inside a 248 px face with no overflow
   (test in Task 3).
5. A resolver built with no tanks (no active cylinder known) marks no cylinder
   active (test in Task 1).

---

### Task 1: Resolver produces per-cylinder readings

**Files:**
- Modify: `lib/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver.dart`
- Test: `test/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver_test.dart`

**Interfaces:**
- Produces:
  - `enum PerdixCylinderKind { left, right, oxygen, diluent, gas, unknown }`
  - `class PerdixCylinderReading { final String tankId; final PerdixCylinderKind kind; final String? gasLabel; final int? duplicateNumber; final double? pressureBar; final bool isActive; }` (const constructor, all named, `gasLabel`/`duplicateNumber`/`pressureBar` optional, `isActive` defaults false)
  - `PerdixFaceData.cylinders: List<PerdixCylinderReading>` (default `const []`; empty unless 2+ cylinders have data)
  - The public `PerdixFaceResolver(...)` constructor keeps its `tanks` parameter and now also uses it for labels; `forSource` uses `computerGasInputs(...).tanks`.

- [ ] **Step 1: Write the failing tests** in a new group `'cylinder readings (#5142)'`, reusing the file's `profile`, `p()`, and the air / EAN50 fixtures:
  - `'single cylinder with data gives no cylinder readings'`: only `tank-air` has points; `r.resolve(10).cylinders` is empty and `tankPressureBar` is unchanged (150).
  - `'two cylinders give one reading each, in tank order'`: both have points; `resolve(10).cylinders.map((c) => c.tankId)` equals `['tank-air', 'tank-ean50']`; kinds both `gas`; gas labels `'Air'`, `'EAN50'`.
  - `'breathed cylinder is marked active'`: with the existing switch at 30, `resolve(10)` has `isActive` true only on `tank-air`, `resolve(35)` only on `tank-ean50`.
  - `'cylinder with no reading now keeps its slot'`: EAN50 series starts at 30; `resolve(10).cylinders` still has 2 entries and the EAN50 entry's `pressureBar` is null.
  - `'sidemount and CCR roles map to kinds'`: tanks with `TankRole.sidemountLeft`, `sidemountRight`, `oxygenSupply`, `diluent` map to `left`, `right`, `oxygen`, `diluent`.
  - `'same label twice is numbered in tank order'`: two `backGas` EAN32 tanks (orders 0, 1) give `duplicateNumber` 1 and 2; a third unique tank has null.
  - `'pressure for an unknown tank id is labelled unknown and sorts last'`: a series keyed `'ghost'` with no tank gives kind `unknown`, last in the list.
  - `'no tanks: nothing is active'`: `PerdixFaceResolver(profile: profile, tankPressures: twoSeries)` (no tanks) gives readings with `isActive` false on all.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver_test.dart`
Expected: compile errors on `cylinders` / `PerdixCylinderKind`.

- [ ] **Step 3: Implement.** Add the enum and class beside `PerdixFaceData`. In the resolver, precompute once in `_` constructor a `List<_CylinderSlot>` (tankId, kind, gasLabel, duplicateNumber) from the ids of `_tankPressures` entries whose list is non-empty, sorted with `sortTankIdsByOrder` (`lib/features/dive_log/presentation/widgets/legend_candidates.dart`); empty when fewer than 2. Kind from `DiveTank.role` (`sidemountLeft`, `sidemountRight`, `oxygenSupply`, `diluent`), else `gas`, or `unknown` when no tank matches. Duplicate numbers count slots sharing the same kind and (for `gas`) the same gas label, numbering 1..n in slot order only when n > 1. In `resolve`, map slots to readings with `pressureBar: sample.tankPressuresBar[slot.tankId]` and `isActive: slot.tankId == _activeTankIdAt(clamped)`. Thread `tanks` into `_` from both constructors.

- [ ] **Step 4: Run to verify they pass** (same command). Expected: all pass, including the existing #4006 tests.

- [ ] **Step 5: Commit** `feat(media): resolve every cylinder's pressure for the overlay`

### Task 2: Strings for the cylinder row

**Files:**
- Modify: `lib/l10n/arb/app_*.arb` (all 25), generated `lib/l10n/arb/app_localizations*.dart`

**Interfaces:**
- Produces getters: `media_perdixOverlay_labelCylinders` (en `CYLINDERS`), `media_perdixOverlay_cylinderLeft` (`LEFT`), `media_perdixOverlay_cylinderRight` (`RIGHT`), `media_perdixOverlay_cylinderOxygen` (`O2`), `media_perdixOverlay_cylinderDiluent` (`DIL`); `media_perdixOverlay_labelTank` en value becomes `CYL`.

- [ ] **Step 1:** Insert the five keys after `media_perdixOverlay_labelTank` in every ARB (anchor on that key: the files are feature-grouped), translated per locale in the same upper-case device style the neighbouring overlay labels use. Change only `app_en.arb`'s `labelTank` value to `CYL`.
- [ ] **Step 2:** Run `flutter gen-l10n`, then `grep -A1 "get media_perdixOverlay_cylinderLeft" lib/l10n/arb/app_localizations_de.dart` shows the German value, not `LEFT`. `git diff --numstat lib/l10n/arb/` shows an even count per locale.
- [ ] **Step 3: Commit** `i18n(media): strings for the overlay's cylinder row`

### Task 3: Smaller face, gaps, small units, tabular figures, border

**Files:**
- Modify: `lib/features/media/presentation/widgets/perdix_overlay/perdix_face.dart`
- Test: `test/features/media/presentation/widgets/perdix_overlay/perdix_face_test.dart`

**Interfaces:**
- Produces: `PerdixFace.defaultWidth = 248.0` (the `width` default); value cells are `Text.rich` whose plain text equals the formatter output; private constants `_largeValueSize = 22.0`, `_valueSize = 13.0`, `_labelSize = 9.0`, `_unitScale = 0.55`.

- [ ] **Step 1: Write the failing tests:**
  - `'face is 248 wide'`: `tester.getSize(find.byType(PerdixFace)).width == 248`.
  - `'deep imperial deco values stay on one line'`: the `deep_imperial_deco` data (depth 61.3 m, ceiling 20.5, TTS 98 min, time 6330 s, feet/psi/F settings) in a 248 face: no exception (`tester.takeException()` null), and every `RenderParagraph` under the face for `201.1ft`, `105:30` has `maxLines == 1` and sits inside a `FittedBox`.
  - `'unit is drawn smaller than the number'`: the `Text.rich` for `18.4m` has a child span `m` whose `fontSize` is less than the root style's.
  - `'values use tabular figures and no monospace family'`: the value style's `fontFeatures` contains `FontFeature.tabularFigures()` and `fontFamily != 'monospace'`.
  - `'columns are separated by a gap'`: in the reef data, `getRect(find.text('NDL')).left - getRect(find.text('18.4m')).right >= 8`.
  - `'panel has a hairline border'`: the panel `Container`'s `BoxDecoration.border` is non-null.
  - Update the existing `'TANK'` expectations to `'CYL'`.
- [ ] **Step 2: Run to verify they fail** (`flutter test test/features/media/presentation/widgets/perdix_overlay/perdix_face_test.dart`).
- [ ] **Step 3: Implement.** Base text style: `Theme.of(context).textTheme.bodyMedium!` copied with the face's size, weight and `fontFeatures: [FontFeature.tabularFigures()]` (comment: a device face's sizes are off the type scale). Rows use `Row(spacing: Spacing.s8, ...)`; padding `EdgeInsets.fromLTRB(Spacing.s12, Spacing.s6, Spacing.s12, Spacing.s8)`; row gap `Spacing.s6`; radius `Radii.r8`; border `Border.all(color: Colors.white.withValues(alpha: 0.18), width: 0.5)` as a named constant. A `_measure(String formatted, String unit)` helper splits the trailing unit (including any leading space) off the formatter's text and returns a `Text.rich` with the unit span at `_unitScale`; when the text does not end with the unit (`--`), it is a single span. Value text is `maxLines: 1, softWrap: false` inside `FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart)`.
- [ ] **Step 4: Run to verify they pass.**
- [ ] **Step 5: Commit** `feat(media): smaller dive computer face that never wraps a value`

### Task 4: Cylinder row on the face

**Files:**
- Modify: `lib/features/media/presentation/widgets/perdix_overlay/perdix_face.dart`
- Test: `test/features/media/presentation/widgets/perdix_overlay/perdix_face_test.dart`

**Interfaces:**
- Consumes: `PerdixFaceData.cylinders`, `PerdixCylinderKind` (Task 1); l10n getters (Task 2).
- Produces: `PerdixFace.cylinderHeadingKey` (`Key('perdix-face-cylinders')`).

- [ ] **Step 1: Write the failing tests:**
  - `'two cylinders: heading and labelled cells, no CYL cell'`: data with readings LEFT 142 active and RIGHT 156: finds `CYLINDERS`, `LEFT`, `RIGHT`, `142 bar`, `156 bar`; `find.text('CYL')` finds nothing.
  - `'active label is inverted, others dimmed'`: the `LEFT` text colour is black and an ancestor `DecoratedBox`/`Container` is filled with `PerdixFace.perdixCyan`; `156 bar` colour has alpha below 1, `142 bar` is opaque white.
  - `'no active cylinder: all values full white'`.
  - `'duplicate number and gas label'`: kind `gas`, gasLabel `EAN50`, duplicateNumber 2 reads `EAN50 2`; `oxygen` reads `O2`, `diluent` `DIL`, `unknown` reads `CYL`.
  - `'missing reading shows --'`: a reading with null pressure shows `--` in its cell.
  - `'four cylinders wrap to a second row'`: the fourth label's top is below the first label's.
- [ ] **Step 2: Run to verify they fail.**
- [ ] **Step 3: Implement.** When `data.cylinders.isNotEmpty`, drop the CYL cell from the bottom row and append: a hairline (top border, same constant as the panel) with `Spacing.s4` above the `CYLINDERS` heading, then rows of 3 cylinder cells built with the same cell widget (label widget instead of plain label text so the active one can be inverted with `Radii.r2` and `Spacing.s2` horizontal padding). Dimmed value colour is a named constant (white at 60%).
- [ ] **Step 4: Run to verify they pass.**
- [ ] **Step 5: Commit** `feat(media): show every cylinder's pressure on the dive computer overlay`

### Task 5: Fit in the viewer and verify

**Files:**
- Test: `test/features/media/presentation/widgets/perdix_overlay/draggable_perdix_overlay_test.dart` (only if a pin on the old size breaks)

- [ ] **Step 1:** Run `flutter test test/features/media/presentation/widgets/perdix_overlay/` files individually by path (`draggable_perdix_overlay_test.dart`, `perdix_face_test.dart`, `perdix_face_resolver_test.dart`) and `test/features/media/presentation/pages/media_viewer_perdix_source_gas_test.dart`. Expected: all pass.
- [ ] **Step 2:** Render the after shots with the throwaway golden harness (reef sidemount, deep imperial deco with 4 cylinders, long metric) and a 5-cylinder face inside a 375 px wide frame; check no overflow. Delete the harness and its goldens afterwards.
- [ ] **Step 3:** `dart format .` and `flutter analyze` clean.
