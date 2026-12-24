import XCTest

@testable import SubmersionWatchCore

final class HeadingTrustTests: XCTestCase {
    private func reading(accuracy: Double, field: Double?) -> HeadingReading {
        HeadingReading(magnetic: 240, accuracyDegrees: accuracy, fieldMicrotesla: field)
    }

    func testAGoodReadingInTheEarthsFieldIsTrusted() {
        XCTAssertEqual(HeadingTrust.assess(reading(accuracy: 10, field: 45)), .trusted)
        XCTAssertEqual(HeadingTrust.assess(reading(accuracy: 20, field: 20)), .trusted)
        XCTAssertEqual(HeadingTrust.assess(reading(accuracy: 0, field: 70)), .trusted)
    }

    func testAnUnknownFieldDoesNotCondemnAGoodReading() {
        XCTAssertEqual(HeadingTrust.assess(reading(accuracy: 10, field: nil)), .trusted)
    }

    func testTheSystemsInvalidAccuracyIsUnreliable() {
        XCTAssertEqual(HeadingTrust.assess(reading(accuracy: -1, field: 45)), .unreliable)
    }

    func testAWideAccuracyIsUnreliable() {
        XCTAssertEqual(HeadingTrust.assess(reading(accuracy: 21, field: 45)), .unreliable)
    }

    func testAFieldFarFromTheEarthsIsUnreliable() {
        // A torch, a scooter motor or a dive computer on the same arm.
        XCTAssertEqual(HeadingTrust.assess(reading(accuracy: 10, field: 150)), .unreliable)
        XCTAssertEqual(HeadingTrust.assess(reading(accuracy: 10, field: 5)), .unreliable)
    }

    func testANonFiniteReadingIsUnreliable() {
        XCTAssertEqual(HeadingTrust.assess(reading(accuracy: .nan, field: 45)), .unreliable)
        XCTAssertEqual(HeadingTrust.assess(reading(accuracy: 10, field: .infinity)), .unreliable)
    }
}
