import XCTest

@testable import SubmersionWatchCore

final class SmokeTests: XCTestCase {
    /// Proves the package builds and that `swift test` finds its tests.
    func testThePackageBuilds() {
        XCTAssertEqual(String(describing: Bearings.self), "Bearings")
    }
}
