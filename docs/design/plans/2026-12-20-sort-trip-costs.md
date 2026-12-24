# Sort trip costs by date Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The trip Costs tab lists planned lines first (A to Z), then paid
lines newest date first, in reading and in an unsaved edit alike.

**Architecture:** A pure ordering function in the trips domain sorts the
lines; `buildTripCostSummary` applies it before building the line rows; the
tab passes the displayed title so the A to Z part follows what the row
shows.

**Tech Stack:** Dart, Flutter, Riverpod, `package:collection` `mergeSort`.

**Spec:** `docs/design/specs/2026-12-20-sort-trip-costs-design.md`

## Global Constraints

- Alphabetical = `TextCollator` from `lib/core/text/text_sort.dart` (case- and
  accent-folded).
- Domain files import no Flutter or l10n.
- Fills and dive rows keep their place after the lines; totals unchanged.
- No new l10n strings, no schema change.

## Review Focus

- Two lines with identical title, status and date: order must not depend on
  input order (tie-break `createdAt`, then `id`).
- A paid line with `paidOn == null`: after dated paid lines, never first.
- Blank description: sorts by the kind name the row shows, not by "".
- Accented or lowercase titles ("écueil", "boat") sort among the rest, not
  after "Z".
- A line marked paid in the sitting moves from the planned block to its
  dated place.

---

### Task 1: The ordering rule

**Files:**
- Create: `lib/features/trips/domain/services/trip_cost_order.dart`
- Test: `test/features/trips/domain/services/trip_cost_order_test.dart`

**Interfaces:**
- Produces: `List<TripCost> sortedTripCosts(Iterable<TripCost> lines, {String Function(TripCost cost)? titleOf})`.
  `titleOf` defaults to `cost.description.trim()`. Returns a new list.

- [ ] **Step 1: Write the failing tests** (helper `_cost(id, title, {status, paidOn, createdAt})`):
  - `planned lines come first, alphabetically`: planned `Nitrox`, paid
    `Accommodation` 12 Mar, planned `boat dives` -> ids in order
    `boat dives, Nitrox, Accommodation`.
  - `paid lines run newest first, A to Z on the same day`: paid `Park` 14 Mar,
    `Deposit` 2 Jan, `Hotel` 14 Mar -> `Hotel, Park, Deposit`.
  - `a paid line with no date follows the dated ones`: paid undated `Tip`,
    paid `Deposit` 2 Jan, planned `Nitrox` -> `Nitrox, Deposit, Tip`.
  - `accents and case fold`: planned `Zebra`, `écueil`, `Boat` -> `Boat, écueil, Zebra`.
  - `full ties fall back to entry order then id`: two planned `Nitrox`, ids
    `b` (created 1 Jan) and `a` (created 2 Jan), given as `[a, b]` -> `b, a`;
    same `createdAt` -> `a, b` whichever input order.
  - `titleOf picks the sort title`: blank descriptions with
    `titleOf: (c) => c.id == 'x' ? 'Rental' : 'Fee'` -> `Fee` line before `Rental`.
- [ ] **Step 2: Run, expect FAIL** (`sortedTripCosts` undefined):
  `flutter test test/features/trips/domain/services/trip_cost_order_test.dart`
- [ ] **Step 3: Implement** with one comparator: status block (planned 0,
  paid dated 1, paid undated 2), then `paidOn` descending, then
  `TextCollator().compare` on `titleOf`, then `createdAt`, then `id`;
  `mergeSort` on a copy.
- [ ] **Step 4: Run, expect PASS.**

### Task 2: Apply it in the summary and the tab

**Files:**
- Modify: `lib/features/trips/domain/services/trip_cost_summary.dart`
- Modify: `lib/features/trips/presentation/widgets/costs/trip_costs_tab.dart`
- Test: `test/features/trips/domain/services/trip_cost_summary_test.dart`
- Test: `test/features/trips/presentation/widgets/costs/trip_costs_tab_test.dart`

**Interfaces:**
- Consumes: `sortedTripCosts` from Task 1.
- Produces: `buildTripCostSummary(..., String Function(TripCost cost)? titleOf)`;
  top-level `String tripCostTitle(AppLocalizations l10n, TripCost cost)` in
  the tab file (trimmed description, else `priceKindName`), used by
  `_LineRow` and passed as `titleOf`.

- [ ] **Step 1: Failing tests:**
  - summary: `line rows come sorted, fills and dives after them`: lines
    planned `Nitrox`, paid `Old` 1 Nov, paid `New` 3 Nov, plus one costed fill
    and one dive cost -> line entry descriptions `Nitrox, New, Old`, then the
    fill entry, then the dive entry.
  - tab: `rows show planned first, then newest paid`: lines paid `Deposit`
    (2 Nov via the existing helper), planned `Nitrox`, paid `Park fee` with
    `paidOn` 5 Nov -> `tester.getTopLeft(find.text(...)).dy` increases
    `Nitrox` < `Park fee` < `Deposit`. Extend `_line` with an optional
    `paidOn`.
- [ ] **Step 2: Run both files, expect FAIL.**
- [ ] **Step 3: Implement:** summary builds line entries from
  `sortedTripCosts(lines, titleOf: titleOf)`; tab passes
  `titleOf: (c) => tripCostTitle(l10n, c)` and `_LineRow` uses
  `tripCostTitle`.
- [ ] **Step 4: Run both files, expect PASS;** `dart format .`;
  `flutter analyze`.
- [ ] **Step 5: Commit** `feat(trips): sort trip costs, planned first then newest paid`
