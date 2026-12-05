import XCTest
import auto_updater_macos

/// Which Sparkle aborts reach Dart as an "error" event. Sparkle aborts every
/// check that finds nothing with SUNoUpdateError, so without this filter the
/// Settings card would read "Error: You're up to date" after each quiet check.
final class AutoUpdaterQuietAbortTests: XCTestCase {

  private func sparkleError(_ code: Int) -> NSError {
    NSError(domain: "SUSparkleErrorDomain", code: code)
  }

  func testNoUpdateFoundIsQuiet() {
    XCTAssertTrue(AutoUpdater.isQuietAbort(sparkleError(1001)))
  }

  func testCancelledInstallAuthorizationIsQuiet() {
    XCTAssertTrue(AutoUpdater.isQuietAbort(sparkleError(4007)))
  }

  func testAFeedFailureIsReported() {
    // SUAppcastError
    XCTAssertFalse(AutoUpdater.isQuietAbort(sparkleError(1002)))
  }

  func testTheSameCodeFromAnotherDomainIsReported() {
    XCTAssertFalse(
      AutoUpdater.isQuietAbort(NSError(domain: NSURLErrorDomain, code: 1001))
    )
  }
}
