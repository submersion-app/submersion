# Landscape on the folded iPhone Duo

Issue: [#6253](https://github.com/submersion-app/submersion/issues/6253)

## Intent

A folded iPhone Duo keeps Submersion in portrait when the phone is turned
sideways. The app should follow the phone there, as it does unfolded and as it
does on every other iPhone. Pull request #5368 added the portrait lock and
records no reason for it.

## Goals

- Every page follows rotation on the outer display.
- The iOS rotation lock still holds. UIKit applies it before the app is asked,
  so this needs no code.
- Folding, unfolding and rotating keep the current page.
- Navigation stays on the edge iOS picks for its system bar, clear of the
  camera and the status column.

## Non-goals

- A setting to turn this on or off. The iOS rotation lock already does that.
- A new layout for the outer display in landscape.
- Changes to the inner display, Split View, iPad or other iPhones.
- The species identification camera, which asks for portrait on every phone.

## Constraints

The outer display is 466 x 678 points in portrait, so 678 x 466 in landscape.
An iPhone SE in landscape is 667 x 375, which the app already allows, so the
new size is slightly larger than one already supported.

In landscape iOS keeps the outer display's system bar vertical, on the camera's
side, so the rail stays (checked on the iPhone Duo simulator, iOS 27.1). The
status text is hidden. Which end of the bar column the camera takes depends on
which way the phone is turned:

| Phone turned | Bar | Camera |
| --- | --- | --- |
| Counter-clockwise | Left | Top of the column |
| Clockwise | Right | Bottom of the column |

With the portrait lock the camera was always at the top, and the rail started
below it. With the camera at the bottom that rule left no room for the rail.

## Approaches

1. **Remove the lock (picked).** The outer display behaves like every other
   window. It mostly deletes native code. The cost is that every page can now
   appear at a size nobody has checked on this device.
2. **Lift the lock only in the full-screen dive profile.** Fewer pages to
   check, but it needs a new channel for Dart to lift the native lock, and
   every other page still ignores the phone.
3. **Remove the lock and design a landscape layout for the outer display.**
   Dropped: the current layouts already cover the size.

## Design

### Native

In `ios/Runner/AppDelegate.swift`, remove:

- the `supportedInterfaceOrientationsFor` override, so `Info.plist` and the
  orientations a page asks for decide, as on other iPhones
- the `portraitLocked` state and its queued geometry request in
  `SystemBarLayoutView.publishLayout`
- `prefersPortraitOnCompactDisplay` and `windowFillsScreen`, which then have no
  callers

`publishLayout` now reports what is reserved at each end of the bar column. An
obstruction in the upper half moves the start of the rail, and one in the lower
half moves its end.

### Dart

`SystemBarLayout` gains `bottom`, and the shell ends the rail there. While the
keyboard is up the body already ends above the camera, so the shell subtracts
the keyboard's height from `bottom` instead of leaving a second gap.

The comment in `fullscreen_profile_page.dart` that describes the native lock is
corrected. A page that turns out to overflow or hide content at 678 x 466 is
fixed in the same pull request.

### Tests

- `RunnerTests.swift`: drop the `windowFillsScreen` cases, and add one that the
  app delegate allows landscape for a phone window.
- `RunnerTests.swift`: which end of the column an obstruction reserves.
- `main_scaffold_insets_test.dart`: the shell at 678 x 466 with the bar on the
  left with the camera above, on the right with the camera below, and
  horizontal. No overflow, and every destination can be reached. The rail also
  ends at the keyboard when that covers the camera.
- `fullscreen_profile_page_test.dart`: the header at 678 x 466 with the bar
  column inset.

### Checks on the Duo simulator

Folded, in both landscape directions: dashboard, dive list, dive details,
full-screen profile, dive edit with the keyboard open, sites map, statistics
and settings. Then fold and unfold from landscape, open and close the
full-screen profile, and confirm the page is kept and rotation still works.

The simulator cannot show the iOS rotation lock or a real hinge. The reporter
has offered to test a beta build for those.

## Left to the builder

How a page that does not fit is adjusted, as long as it uses the existing
layout helpers and other window sizes do not change.
