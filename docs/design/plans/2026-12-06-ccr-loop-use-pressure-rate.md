# CCR loop use as a pressure rate Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A CCR loop cylinder with no known volume shows "Loop use X bar/min" (or psi/min) on the Cylinders card (issue #1908).

**Architecture:** `ccrDiveUse` already splits each cylinder's pressure drops into loop and bailout drops; it gains the bar lost on the loop and its per-minute rate. `GasAnalysisService` copies the rate onto `CylinderSac`, and the Cylinders card shows it in place of the L/min loop rate when that is null.

**Tech Stack:** Flutter, Dart, flutter_test.

**Spec:** `docs/design/specs/2026-12-06-ccr-loop-use-pressure-rate-design.md`

## Global Constraints

- One rate per cylinder: L/min when the volume is known, pressure per minute only when it is not.
- The pressure rate reads the same loop drops as the litres figure (after the minimum-drop rule).
- Pressure rate decimals: one more than SAC (bar 2, psi 1).
- No new strings: reuse `diveLog_cylinders_loopUse` ("Loop use {rate}") and key `tank-loop-use-<tankId>`.
- No change to open-circuit rows, bailout SAC, or the segments card.

## Review Focus

- An unmarked cylinder that only cooled (drop at or under the minimum) must get no pressure rate, as it gets no litres: test in Task 1.
- A dive with no loop time (bailed out from the start, or no runtime) must give a null pressure rate, not a division by zero: test in Task 1.
- A cylinder with a volume must not show both lines: test in Task 3.
- Imperial divers must see psi/min with one decimal: tests in Tasks 2 and 3.
- A suit inflation bottle or a Hydrotank keeps no loop line, through the existing `breathing && !waterDriven` gate: covered by the existing suit inflation and hydrotank tests, which must stay green.

---

### Task 1: Loop pressure and its rate in `ccrDiveUse`

**Files:**
- Modify: `lib/features/dive_log/domain/services/ccr_cylinder_use.dart` (`CcrCylinderUse`, the per-cylinder builder near line 245)
- Test: `test/features/dive_log/domain/services/ccr_cylinder_use_test.dart`

**Interfaces:**
- Produces: `CcrCylinderUse.loopBar` (`double`, default 0) and `CcrCylinderUse.loopBarRate` (`double?`), both independent of the volume.

- [ ] **Step 1: Write the failing tests** in a new group `'the loop pressure rate'`:
  - `'a cylinder with no size still gives a pressure rate'`: `_use([_tank('o2', TankRole.oxygenSupply, volume: null, o2: 100, start: 174, end: 102)])`; expect `loopBar` 72, `loopBarRate` closeTo(1.2, 1e-9), `loopRate` isNull.
  - `'a sized cylinder gives both rates'`: same tank with `volume: 1.5`; expect `loopBarRate` closeTo(1.2, 1e-9) and `loopRate` isNotNull.
  - `'gas under the minimum drop gives no pressure rate'`: `_tank('b', TankRole.bailout, start: 200, end: 187)`; expect `loopBar` 0 and `loopBarRate` isNull.
  - `'no loop time gives no pressure rate'`: the O2 tank above with `diveEnd: 0`; expect `loopBarRate` isNull.
  - In the existing `'a shared cylinder splits loop and bailout'` test, add: `loopBar + bailoutBar` equals the cylinder's whole drop, and `loopBar` is greater than 0.
- [ ] **Step 2: Run** `flutter test test/features/dive_log/domain/services/ccr_cylinder_use_test.dart`. Expected: compile failure on `loopBar`.
- [ ] **Step 3: Implement.** Add the two fields with doc comments. Take `loopBar` from `_totalBar(loopDrops)` after the minimum-drop rule clears `loopDrops` (the existing local `loopBar` is read before it; recompute or rename). `loopBarRate: _perMinute(loopBar, loopSeconds)`; rename `_perMinute`'s parameter from `liters` to `amount`.
- [ ] **Step 4: Run** the same test file. Expected: all pass.
- [ ] **Step 5: Commit** `feat(dive-log): work out a CCR cylinder's loop pressure rate`.

### Task 2: Carry the rate on `CylinderSac`, and its formatter

**Files:**
- Modify: `lib/features/dive_log/domain/entities/cylinder_sac.dart` (field, constructor, `copyWith`, `props`)
- Modify: `lib/features/dive_log/data/services/gas_analysis_service_ccr.dart` (pass `loopBarRate: cylinder.loopBarRate`)
- Modify: `lib/core/utils/unit_formatter.dart` (beside `formatSac`)
- Test: `test/features/dive_log/data/services/gas_analysis_service_ccr_test.dart`, the existing `UnitFormatter` test file

**Interfaces:**
- Consumes: `CcrCylinderUse.loopBarRate` (Task 1).
- Produces: `CylinderSac.loopBarRate` (`double?`, bar/min, null off the loop); `UnitFormatter.formatLoopPressureRate(double barPerMin) -> String`.

- [ ] **Step 1: Write the failing tests.**
  - Service: `'an O2 cylinder with no size gets a pressure loop rate'`: `_dive(tanks: [_left, _right, _o2WithoutVolume])` where `_o2WithoutVolume` is `_o2` with `volume: null` (a const declared without it); expect the `o2` row's `loopBarRate` closeTo(1.2, 1e-9) and `loopRate` isNull.
  - Formatter: `formatLoopPressureRate(1.2)` is `'1.20 bar/min'` under default settings and `'17.4 psi/min'` under `PressureUnit.psi`.
- [ ] **Step 2: Run** both test files. Expected: compile failures.
- [ ] **Step 3: Implement.** The field with a doc comment (no depth correction, as `loopRate`; null off the loop), in `copyWith` and `props`. The formatter uses `convertSac`, `sacSymbol`, and `sacDecimals + 1`, exposed as `int get loopPressureRateDecimals`.
- [ ] **Step 4: Run** both test files. Expected: pass.
- [ ] **Step 5: Commit** `feat(dive-log): carry the loop pressure rate to the cylinder rows`.

### Task 3: Show it on the Cylinders card

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/cylinders_card.dart` (the `loopRate` line near 603)
- Test: `test/features/dive_log/presentation/widgets/cylinders_card_ccr_test.dart`

**Interfaces:**
- Consumes: `CylinderSac.loopBarRate`, `UnitFormatter.formatLoopPressureRate` (Task 2).

- [ ] **Step 1: Write the failing tests.** Let `_row` take `loopBarRate` and a `sized` flag (`tankVolume: sized ? (tankVolume ?? 1.5) : null`).
  - `'a cylinder with no size shows Loop use in bar per minute'`: `_row(loopBarRate: 1.2, sized: false)` and a tank without volume; the `tank-loop-use-tank` text is `'Loop use 1.20 bar/min'`.
  - `'in psi per minute for an imperial diver'`: same with `AppSettings(pressureUnit: PressureUnit.psi)`; text `'Loop use 17.4 psi/min'`.
  - `'a sized cylinder shows only the litres rate'`: `_row(loopRate: 1.8, loopBarRate: 1.2)`; `find.textContaining('bar/min')` findsNothing and `'Loop use 1.8 L/min'` findsOneWidget.
- [ ] **Step 2: Run** the test file. Expected: the first two fail.
- [ ] **Step 3: Implement.** Pick the text from `loopRate` (formatRmv) when present, else `loopBarRate` (formatLoopPressureRate); one `Text` with the same key.
- [ ] **Step 4: Run** the test file plus `cylinders_card_suit_inflation_test.dart` and `cylinders_card_hydrotank_test.dart`. Expected: pass.
- [ ] **Step 5:** `dart format .`, `flutter analyze`. Commit `feat(dive-log): show loop use in bar per minute when a cylinder has no size`.
