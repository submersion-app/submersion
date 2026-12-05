import XCTest
import auto_updater_macos

/// What Check for Updates does while Sparkle is busy (issue #5346).
///
/// Sparkle ignores `checkForUpdates` while a background session runs, so the
/// gate holds the user's request and replays it once Sparkle can take it.
final class UserUpdateCheckGateTests: XCTestCase {

  private var canCheck = true
  private var checks = 0
  private var scheduled: [() -> Void] = []

  private func makeGate() -> UserUpdateCheckGate {
    UserUpdateCheckGate(
      canCheck: { [unowned self] in self.canCheck },
      check: { [unowned self] in self.checks += 1 },
      schedule: { [unowned self] work in self.scheduled.append(work) }
    )
  }

  /// Runs whatever the gate deferred to a later main-queue turn.
  private func runScheduled() {
    let work = scheduled
    scheduled = []
    work.forEach { $0() }
  }

  func testChecksAtOnceWhenSparkleIsIdle() {
    let gate = makeGate()

    gate.request()

    XCTAssertEqual(checks, 1)
    XCTAssertFalse(gate.isPending)
  }

  func testHoldsTheRequestWhileABackgroundSessionRuns() {
    canCheck = false
    let gate = makeGate()

    gate.request()

    XCTAssertEqual(checks, 0)
    XCTAssertTrue(gate.isPending)
  }

  func testChecksOnceTheBackgroundSessionEnds() {
    canCheck = false
    let gate = makeGate()
    gate.request()

    canCheck = true
    gate.canCheckForUpdatesDidChange()
    runScheduled()

    XCTAssertEqual(checks, 1)
    XCTAssertFalse(gate.isPending)
  }

  /// Sparkle sets canCheckForUpdates to YES before it clears
  /// sessionInProgress on one of its teardown paths, and checkForUpdates
  /// ignores the call while the session flag is still set. The replay must
  /// therefore wait for a later turn, never run inside the change callback.
  func testNeverChecksInsideTheChangeCallback() {
    canCheck = false
    let gate = makeGate()
    gate.request()

    canCheck = true
    gate.canCheckForUpdatesDidChange()

    XCTAssertEqual(checks, 0)
    XCTAssertTrue(gate.isPending)
  }

  /// A session can start again before the deferred turn runs, as when Sparkle
  /// resumes a downloaded update straight after the check that found it.
  func testStaysPendingWhenSparkleIsBusyAgainByTheDeferredTurn() {
    canCheck = false
    let gate = makeGate()
    gate.request()

    canCheck = true
    gate.canCheckForUpdatesDidChange()
    canCheck = false
    runScheduled()

    XCTAssertEqual(checks, 0)
    XCTAssertTrue(gate.isPending)

    canCheck = true
    gate.canCheckForUpdatesDidChange()
    runScheduled()

    XCTAssertEqual(checks, 1)
  }

  func testRepeatedClicksWhileBusyGiveOneCheck() {
    canCheck = false
    let gate = makeGate()
    gate.request()
    gate.request()
    gate.request()

    canCheck = true
    gate.canCheckForUpdatesDidChange()
    gate.canCheckForUpdatesDidChange()
    runScheduled()

    XCTAssertEqual(checks, 1)
  }

  /// A click after Sparkle frees up but before the queued replay runs checks
  /// at once, and the replay then finds nothing left to do.
  func testAClickWhileAReplayIsQueuedChecksOnce() {
    canCheck = false
    let gate = makeGate()
    gate.request()

    canCheck = true
    gate.canCheckForUpdatesDidChange()
    gate.request()
    runScheduled()

    XCTAssertEqual(checks, 1)
    XCTAssertFalse(gate.isPending)
  }

  func testIgnoresChangesWhenNobodyAsked() {
    let gate = makeGate()

    gate.canCheckForUpdatesDidChange()
    runScheduled()

    XCTAssertEqual(checks, 0)
    XCTAssertFalse(gate.isPending)
  }

  func testDefaultScheduleRunsOnALaterMainQueueTurn() {
    canCheck = false
    let checked = expectation(description: "check")
    var ran = false
    let gate = UserUpdateCheckGate(
      canCheck: { [unowned self] in self.canCheck },
      check: {
        ran = true
        checked.fulfill()
      }
    )
    gate.request()

    canCheck = true
    gate.canCheckForUpdatesDidChange()
    XCTAssertFalse(ran)

    wait(for: [checked], timeout: 5)
  }
}
