# Folded Duo Landscape Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in the session itself. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Submersion follows the phone's rotation on the folded iPhone Duo, on every page.

**Architecture:** The portrait lock is one native rule in the app delegate, plus code in the system bar observer that re-applies it after folding. Both go, so `Info.plist` and the orientations a page asks for decide, as on other iPhones. The Flutter shell already places its navigation from the system bar iOS reports.

**Tech Stack:** Swift/UIKit, Flutter, XCTest, `flutter_test`.

**Spec:** [2026-12-30-folded-duo-landscape-design.md](../specs/2026-12-30-folded-duo-landscape-design.md)

## Global Constraints

- The outer display in landscape is 678 x 466 points.
- The inner display, Split View, iPad and other iPhones do not change.
- The species identification camera stays portrait.
- No new setting and no new layout for the outer display.
- Run only the changed test files locally; the pre-push hook and CI run the rest.

## Review Focus

- Leaving the full-screen profile while held sideways: the app stays in landscape (Task 3, on the simulator).
- Unfolding or folding while in landscape: same page, rotation still works (Task 3, on the simulator).
- A status column that takes much of the 466 point height: every rail destination can still be scrolled to and tapped (Task 2).
- The keyboard open on a dive edit form at 466 points high: the focused field stays visible (Task 3, on the simulator).
- The full-screen profile header beside a bar column on either side: no overflow (Task 2).

---

### Task 1: Remove the native lock

**Files:**
- Modify: `ios/Runner/AppDelegate.swift`
- Modify: `ios/RunnerTests/RunnerTests.swift`
- Modify: `.github/workflows/ios-runner-tests.yml` (header comment)
- Modify: `lib/features/dive_log/presentation/pages/fullscreen_profile_page.dart` (comment in `dispose`)

- [ ] **Step 1: Write the failing test**, replacing `testOnlyAFullScreenWindowCountsAsTheOuterDisplay`:

```swift
  func testThePhoneWindowAllowsLandscape() throws {
    let scene = try XCTUnwrap(
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = try XCTUnwrap(scene.windows.first)
    let allowed = UIApplication.shared.supportedInterfaceOrientations(for: window)
    XCTAssertTrue(allowed.contains([.portrait, .landscapeLeft, .landscapeRight]))
  }
```

- [ ] **Step 2: Run it on a folded iPhone Duo simulator** with the `xcodebuild test` command from `ios-runner-tests.yml`. Expected: FAIL. On other iPhones it passes before and after, since only the Duo was locked.
- [ ] **Step 3: Delete from `AppDelegate.swift`** the `supportedInterfaceOrientationsFor` override, `portraitLocked`, the block in `publishLayout` that uses it, `prefersPortraitOnCompactDisplay` and `windowFillsScreen`. `publishLayout` still returns early without a window or superview.
- [ ] **Step 4: Run it again** on the Duo. Expected: PASS, with the rest of `RunnerTests`.
- [ ] **Step 5: Correct the two comments** that name the lock.
- [ ] **Step 6: Commit** `feat(ios): allow landscape on the folded iPhone Duo`.

### Task 2: Pin the shell and the profile header at 678 x 466

**Files:**
- Test: `test/shared/widgets/main_scaffold_insets_test.dart`
- Test: `test/features/dive_log/presentation/pages/fullscreen_profile_page_test.dart`

These cover layouts that should already work, so they are expected to pass at once. A failure is a misfit to fix in this task.

- [ ] **Step 1: Shell with a bar on `left` and on `right`** (`SystemBarLayout(edge: edge, top: 136, width: 72)`). Expect the rail on that edge, 72 wide, starting at 136; no `NavigationBar`; the last destination can be scrolled into view with its bottom at or above 466; no exception.
- [ ] **Step 2: Shell with a horizontal bar** (`SystemBarLayout(edge: 'horizontal')`). Expect a `NavigationBar` and no `NavigationRail`.
- [ ] **Step 3: Profile header** at 678 x 466 with a 95 point inset on the left, then on the right. Expect no exception.
- [ ] **Step 4: Run both files.** Expected: PASS.
- [ ] **Step 5: Commit** `test(ios): cover the folded Duo in landscape`.

### Task 3: Check the app on the Duo simulator

- [ ] **Step 1: Folded, in each landscape direction,** open the dashboard, dive list, dive details, full-screen profile, dive edit with the keyboard open, sites map, statistics and settings. Expect nothing cut off, covered by the camera or status column, or out of reach.
- [ ] **Step 2: Record where iOS puts the system bar** in the spec's Constraints section, replacing "not yet confirmed". If its real sizes differ from the ones in Task 2, use the real ones there.
- [ ] **Step 3: From landscape,** unfold, rotate, and fold again; open and close the full-screen profile. Expect the same page and working rotation.
- [ ] **Step 4: Fix any page that does not fit,** each with a widget test at 678 x 466 that fails first, committed as `fix(<scope>): <page> on a short landscape window`.
- [ ] **Step 5: Take the after screenshots.**
