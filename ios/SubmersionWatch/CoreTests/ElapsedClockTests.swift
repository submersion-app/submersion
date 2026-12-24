import XCTest

@testable import SubmersionWatchCore

final class ElapsedClockTests: XCTestCase {
    func testALengthReadsAsHoursMinutesAndSeconds() {
        XCTAssertEqual(ElapsedClock.text(0), "0:00:00")
        XCTAssertEqual(ElapsedClock.text(59), "0:00:59")
        XCTAssertEqual(ElapsedClock.text(4339), "1:12:19")
        XCTAssertEqual(ElapsedClock.text(86_399), "23:59:59")
    }

    func testPartOfASecondIsNotCountedYet() {
        XCTAssertEqual(ElapsedClock.text(59.9), "0:00:59")
    }

    func testLongIntervalsKeepCountingHours() {
        XCTAssertEqual(ElapsedClock.text(48 * 3600), "48:00:00")
        XCTAssertEqual(ElapsedClock.text(100 * 3600 + 61), "100:01:01")
    }

    func testANegativeOrUnreadableLengthIsZero() {
        XCTAssertEqual(ElapsedClock.text(-5), "0:00:00")
        XCTAssertEqual(ElapsedClock.text(.nan), "0:00:00")
        XCTAssertEqual(ElapsedClock.text(.infinity), "0:00:00")
    }
}
