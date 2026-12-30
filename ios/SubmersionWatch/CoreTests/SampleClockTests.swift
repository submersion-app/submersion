import XCTest

@testable import SubmersionWatchCore

final class SampleClockTests: XCTestCase {
    func testTheFirstSampleIsPlacedByTheWallClock() {
        let clock = SampleClock()
        XCTAssertEqual(clock.seconds(sensorTimestamp: 5000, sinceStart: 0.12), 0.12)
    }

    func testLaterSamplesFollowTheSensorNotTheWallClock() {
        // The watch's clock is corrected by two seconds during the dive:
        // the sensor's own time is not, and the samples stay evenly spaced.
        let clock = SampleClock()
        _ = clock.seconds(sensorTimestamp: 5000, sinceStart: 0.12)
        XCTAssertEqual(
            clock.seconds(sensorTimestamp: 5000.1, sinceStart: 0.22), 0.22, accuracy: 1e-9)
        XCTAssertEqual(
            clock.seconds(sensorTimestamp: 5000.2, sinceStart: 2.32), 0.32, accuracy: 1e-9)
        XCTAssertEqual(
            clock.seconds(sensorTimestamp: 5000.3, sinceStart: -1.5), 0.42, accuracy: 1e-9)
    }
}
