import XCTest

@testable import SubmersionWatchCore

final class BearingsTests: XCTestCase {
    func testNormalizeHoldsABearingOnTheCompass() {
        XCTAssertEqual(Bearings.normalize(275), 275)
        XCTAssertEqual(Bearings.normalize(360), 0)
        XCTAssertEqual(Bearings.normalize(725), 5)
        XCTAssertEqual(Bearings.normalize(-10), 350)
        XCTAssertEqual(Bearings.normalize(0), 0)
    }

    func testNormalizeNeverReturnsThreeSixty() {
        // A tiny negative number wraps to a value that rounds to 360.
        XCTAssertEqual(Bearings.normalize(-1e-20), 0)
        XCTAssertLessThan(Bearings.normalize(-1e-13), 360)
    }

    func testWholeDegreesAreOnTheCompassToo() {
        // 359.7 rounds to 360, which is north.
        XCTAssertEqual(Bearings.wholeDegrees(359.7), 0)
        XCTAssertEqual(Bearings.wholeDegrees(0.4), 0)
        XCTAssertEqual(Bearings.wholeDegrees(274.5), 275)
        XCTAssertEqual(Bearings.wholeDegrees(-0.6), 359)
        XCTAssertEqual(Bearings.wholeDegrees(360), 0)
    }

    func testReciprocalIsTheWayBack() {
        XCTAssertEqual(Bearings.reciprocal(240), 60)
        XCTAssertEqual(Bearings.reciprocal(60), 240)
        XCTAssertEqual(Bearings.reciprocal(0), 180)
        XCTAssertEqual(Bearings.reciprocal(180), 0)
        XCTAssertEqual(Bearings.reciprocal(359), 179)
    }

    func testOffCourseCrossesNorthTheShortWay() {
        // Positive is right of the bearing, negative left.
        XCTAssertEqual(Bearings.offCourse(heading: 5, bearing: 355), 10)
        XCTAssertEqual(Bearings.offCourse(heading: 355, bearing: 5), -10)
        XCTAssertEqual(Bearings.offCourse(heading: 247, bearing: 240), 7)
        XCTAssertEqual(Bearings.offCourse(heading: 240, bearing: 240), 0)
    }

    func testDeadAsternIsOneHundredEightyNotMinus() {
        XCTAssertEqual(Bearings.offCourse(heading: 60, bearing: 240), 180)
        XCTAssertEqual(Bearings.offCourse(heading: 240, bearing: 60), 180)
    }

    func testMagneticFromTrueSubtractsEastDeclination() {
        XCTAssertEqual(Bearings.magnetic(fromTrue: 5, declination: 12), 353)
        XCTAssertEqual(Bearings.magnetic(fromTrue: 350, declination: -15), 5)
        XCTAssertEqual(Bearings.magnetic(fromTrue: 90, declination: 0), 90)
    }

    func testCardinalIndexWrapsAtNorth() {
        XCTAssertEqual(Bearings.cardinalIndex(0), 0)
        XCTAssertEqual(Bearings.cardinalIndex(359.6), 0)
        XCTAssertEqual(Bearings.cardinalIndex(22.4), 0)
        XCTAssertEqual(Bearings.cardinalIndex(22.5), 1)
        XCTAssertEqual(Bearings.cardinalIndex(275), 6)
        XCTAssertEqual(Bearings.cardinalIndex(-90), 6)
        XCTAssertEqual(Bearings.cardinalIndex(337.4), 7)
    }

    func testInitialBearingAlongTheEquatorAndAMeridian() {
        let origin = GeoPoint(lat: 0, lon: 0)
        XCTAssertEqual(
            Bearings.initialBearing(from: origin, to: GeoPoint(lat: 0, lon: 1)), 90, accuracy: 0.01)
        XCTAssertEqual(
            Bearings.initialBearing(from: origin, to: GeoPoint(lat: 0, lon: -1)), 270, accuracy: 0.01)
        XCTAssertEqual(
            Bearings.initialBearing(from: origin, to: GeoPoint(lat: 1, lon: 0)), 0, accuracy: 0.01)
        XCTAssertEqual(
            Bearings.initialBearing(from: origin, to: GeoPoint(lat: -1, lon: 0)), 180, accuracy: 0.01)
    }

    func testBearingAcrossTheDateLineGoesTheShortWay() {
        let west = GeoPoint(lat: 0, lon: 179.9)
        let east = GeoPoint(lat: 0, lon: -179.9)
        XCTAssertEqual(Bearings.initialBearing(from: west, to: east), 90, accuracy: 0.01)
        XCTAssertEqual(Bearings.distanceMeters(from: west, to: east), 22_239, accuracy: 5)
    }

    func testDistanceOfOneDegreeOfLongitudeAtTheEquator() {
        let origin = GeoPoint(lat: 0, lon: 0)
        XCTAssertEqual(
            Bearings.distanceMeters(from: origin, to: GeoPoint(lat: 0, lon: 1)), 111_195, accuracy: 5)
        XCTAssertEqual(Bearings.distanceMeters(from: origin, to: origin), 0)
    }

    func testABearingToTheSamePointIsNorthNotNotANumber() {
        let point = GeoPoint(lat: 47.6, lon: -122.3)
        XCTAssertEqual(Bearings.initialBearing(from: point, to: point), 0)
    }

    func testACrownTurnMovesTheBearingByTheSizeOfTheTurn() {
        // Where the crown stands is not used, only how far it moved: it
        // was left at 200 and the bearing is 090.
        XCTAssertEqual(Bearings.afterCrownTurn(from: 200, to: 201, running: 90), 91)
        XCTAssertEqual(Bearings.afterCrownTurn(from: 200, to: 199, running: 90), 89)
    }

    func testACrownTurnKeepsTheFractionWhileTheCrownIsMoving() {
        // The crown reports fractions of a degree as it turns and a whole
        // number once it rests. Rounded at each step, a turn made of small
        // moves would never add up to a degree.
        var running = 90.0
        for (old, value) in [(200.0, 200.3), (200.3, 200.6), (200.6, 200.9), (200.9, 201.0)] {
            running = Bearings.afterCrownTurn(from: old, to: value, running: running)
        }
        XCTAssertEqual(running, 91, accuracy: 0.000_001)
        XCTAssertEqual(Bearings.wholeDegrees(running), 91)
    }

    func testACrownTurnCrossesNorthOnTheCrownAndOnTheCompass() {
        // The crown wraps from just under 360 to 0, which is a small turn
        // and not one of nearly a full circle.
        XCTAssertEqual(Bearings.afterCrownTurn(from: 359.5, to: 0.5, running: 90), 91)
        XCTAssertEqual(Bearings.afterCrownTurn(from: 0.5, to: 359.5, running: 90), 89)
        XCTAssertEqual(Bearings.afterCrownTurn(from: 10, to: 11, running: 359.5), 0.5)
        XCTAssertEqual(Bearings.afterCrownTurn(from: 11, to: 10, running: 0.5), 359.5)
    }
}
