# Trim side view level line Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Draw a dashed horizontal level line through the float point on the trim calculator's side view, matching the behind view's line.

**Architecture:** One shared helper paints a dashed horizontal line; the behind painter switches to it (no visible change) and the side painter calls it first, in untilted canvas space, at the float point's canvas height. `TrimFigure` passes the theme's `outlineVariant`.

**Tech Stack:** Flutter `CustomPainter`, flutter_test.

**Spec:** `docs/design/specs/2026-12-18-trim-side-view-level-line-design.md`

## Global Constraints

- Line: 1 logical pixel wide, 4 on and 4 off, `ColorScheme.outlineVariant`.
- Always drawn, at every tilt, including level.
- Never turns with the diver; painted before the figure, leaders and chips.
- No angle readout; no change to the behind view's look, the chips, drag targets or semantics.
- Colours come from the theme, never literals (docs/developer/ui-conventions.md).

## Review Focus

- Full 20 degree tilt either way: the line stays horizontal through the pivot, not tipped with the body. Pinned by the Task 2 painter test at a non-zero tilt.
- Dark theme: `outlineVariant` must still read on the dark card. Checked in the after screenshots (light and dark).
- Phone width (about 360) and desktop width: the line spans the whole canvas, never ends short. Pinned by the Task 2 test asserting it runs 0 to the canvas width.
- Chips drawn over the line: paint order puts the line first. Pinned by the Task 2 order assertion.
- The behind view looks the same after the refactor. Pinned by the existing behind view tests plus the Task 1 helper test.

---

### Task 1: Shared dashed level line helper, used by the behind view

**Files:**
- Create: `lib/features/trim_calculator/presentation/widgets/trim_level_line.dart`
- Modify: `lib/features/trim_calculator/presentation/widgets/trim_behind_painter.dart:92-108` (drop `_dash` and the loop, call the helper)
- Test: `test/features/trim_calculator/presentation/widgets/trim_level_line_test.dart`

**Interfaces:**
- Produces: `const double kTrimLevelDash = 4;` and
  `void paintTrimLevelLine(Canvas canvas, {required double y, required double fromX, required double toX, required Color color})`
  which draws 1 px dashes of `kTrimLevelDash` with gaps of `kTrimLevelDash` from `fromX` to `toX` at height `y`, the last dash clipped at `toX`.

- [ ] **Step 1: Write the failing test** `dashes run from start to end at one height, 4 on and 4 off`: paint with `y: 10, fromX: 0, toX: 30` into a canvas that records `drawLine`; expect segments `(0,10)-(4,10)`, `(8,10)-(12,10)`, `(16,10)-(20,10)`, `(24,10)-(28,10)`, every paint with the given colour and stroke width 1. Second test `the last dash stops at the end`: `toX: 26` gives a last segment `(24,10)-(26,10)`.
- [ ] **Step 2: Run** `flutter test test/features/trim_calculator/presentation/widgets/trim_level_line_test.dart`; expect a compile failure (no such file).
- [ ] **Step 3: Implement** the helper, then make `TrimBehindPainter.paint` call it with `y: from.dy, fromX: from.dx, toX: to.dx, color: colors.level`.
- [ ] **Step 4: Run** the new test and `test/features/trim_calculator/presentation/widgets/trim_behind_view_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `refactor(trim-calculator): share the dashed level line`.

### Task 2: The side view draws the level line

**Files:**
- Modify: `lib/features/trim_calculator/presentation/widgets/trim_figure_painter.dart` (new required `levelColor`, paint it first, include in `shouldRepaint`)
- Modify: `lib/features/trim_calculator/presentation/widgets/trim_figure.dart` (pass `levelColor: scheme.outlineVariant`)
- Test: `test/features/trim_calculator/presentation/widgets/trim_figure_test.dart` (new group; `_RecordingCanvas` also records `drawLine` and the order of every draw call)

**Interfaces:**
- Consumes: `paintTrimLevelLine` from Task 1.
- Produces: `TrimFigurePainter({..., required Color levelColor, ...})`; `final Color levelColor;`.

- [ ] **Step 1: Write the failing tests** in a group `a level line through the pivot`, with a feet-heavy scene (lead of 3 kg at `TrimSpot.ankles`) and `expect(s.trimIn(TrimPose.standard).tiltDeg, isNot(0))`:
  - `it is level through the float point while the diver tilts`: every recorded line in `painter.levelColor` has `p1.dy == p2.dy == geometry.toCanvas(geometry.floatPoint).dy` (within 1e-9), the first starts at x 0 and the last ends at the canvas width (400).
  - `it is painted before the diver and the chips`: the first recorded draw call is a level line, and every level-colour line comes before the first `drawPath`.
  - `it takes the theme's outline variant`: `painter.levelColor == Theme.of(context).colorScheme.outlineVariant` for light and dark.
- [ ] **Step 2: Run** `flutter test test/features/trim_calculator/presentation/widgets/trim_figure_test.dart`; expect FAIL (no `levelColor`).
- [ ] **Step 3: Implement**: in `paint`, before `canvas.save()`, call `paintTrimLevelLine(canvas, y: geometry.toCanvas(geometry.floatPoint).dy, fromX: 0, toX: size.width, color: levelColor)`; add `old.levelColor != levelColor` to `shouldRepaint`; pass `scheme.outlineVariant` from `TrimFigure`. Update the class doc to mention the line.
- [ ] **Step 4: Run** the figure test and `trim_stage_test.dart`; expect PASS. Then `dart format .` and `flutter analyze`.
- [ ] **Step 5: Commit** `feat(trim-calculator): show where level is on the side view`.
