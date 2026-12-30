import XCTest

@testable import SubmersionWatchCore

final class SitesRequestGateTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_000_000)

    func testAsksOncePerList() {
        var gate = SitesRequestGate()
        XCTAssertTrue(gate.shouldAsk(for: "a", now: t0))
        XCTAssertFalse(gate.shouldAsk(for: "a", now: t0.addingTimeInterval(30)))
        // Another list is another question.
        XCTAssertTrue(gate.shouldAsk(for: "b", now: t0.addingTimeInterval(31)))
    }

    func testAsksAgainWhenNoListCame() {
        // The transfer can fail on the phone's side, where nothing tells
        // the watch.
        var gate = SitesRequestGate()
        XCTAssertTrue(gate.shouldAsk(for: "a", now: t0))
        let justBefore = t0.addingTimeInterval(SitesRequestGate.retryAfter - 1)
        XCTAssertFalse(gate.shouldAsk(for: "a", now: justBefore))
        let after = t0.addingTimeInterval(SitesRequestGate.retryAfter)
        XCTAssertTrue(gate.shouldAsk(for: "a", now: after))
        // And then waits again from that question.
        XCTAssertFalse(gate.shouldAsk(for: "a", now: after.addingTimeInterval(60)))
    }

    func testForgettingLetsTheSameListBeAskedForAtOnce() {
        var gate = SitesRequestGate()
        XCTAssertTrue(gate.shouldAsk(for: "a", now: t0))
        gate.forget()
        XCTAssertTrue(gate.shouldAsk(for: "a", now: t0.addingTimeInterval(1)))
    }

    func testAClockSetBackDoesNotAskAgainEarly() {
        var gate = SitesRequestGate()
        XCTAssertTrue(gate.shouldAsk(for: "a", now: t0))
        XCTAssertFalse(gate.shouldAsk(for: "a", now: t0.addingTimeInterval(-3600)))
    }
}
