import XCTest

@testable import SubmersionWatchCore

final class DistanceDisplayTests: XCTestCase {
    private func text(_ meters: Double, _ unit: DistanceUnit) -> DistanceText {
        DistanceDisplay.text(meters: meters, unit: unit, locale: Locale(identifier: "en_US"))
    }

    func testTheDecimalMarkFollowsTheLocale() {
        XCTAssertEqual(
            DistanceDisplay.text(meters: 1740, unit: .kilometers, locale: Locale(identifier: "de_DE")),
            DistanceText(value: "1,7", unit: .km))
    }

    func testThousandsAreNotGrouped() {
        XCTAssertEqual(text(4_900, .miles).value, "3.0")
        XCTAssertEqual(text(3_000_000, .kilometers).value, "3000")
    }

    func testMetricIsMetresBelowAKilometre() {
        XCTAssertEqual(text(180, .kilometers), DistanceText(value: "180", unit: .m))
        XCTAssertEqual(text(0, .kilometers), DistanceText(value: "0", unit: .m))
        XCTAssertEqual(text(999.4, .kilometers), DistanceText(value: "999", unit: .m))
    }

    func testMetricIsKilometresFromOneThousandMetres() {
        XCTAssertEqual(text(1000, .kilometers), DistanceText(value: "1.0", unit: .km))
        XCTAssertEqual(text(1740, .kilometers), DistanceText(value: "1.7", unit: .km))
        XCTAssertEqual(text(12_400, .kilometers), DistanceText(value: "12", unit: .km))
    }

    func testImperialIsFeetBelowAMile() {
        XCTAssertEqual(text(180, .miles), DistanceText(value: "591", unit: .ft))
        XCTAssertEqual(text(0, .miles), DistanceText(value: "0", unit: .ft))
    }

    func testImperialIsMilesFromOneMile() {
        XCTAssertEqual(text(1700, .miles), DistanceText(value: "1.1", unit: .mi))
        XCTAssertEqual(text(32_187, .miles), DistanceText(value: "20", unit: .mi))
    }

    func testANegativeOrNonFiniteDistanceReadsAsZero() {
        XCTAssertEqual(text(-5, .kilometers), DistanceText(value: "0", unit: .m))
        XCTAssertEqual(text(.nan, .miles), DistanceText(value: "0", unit: .ft))
    }
}
