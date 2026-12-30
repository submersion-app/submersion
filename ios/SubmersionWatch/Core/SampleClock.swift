import Foundation

/// The time of each sample in a recording, from the sensor's own clock.
///
/// The first sample is placed by the wall clock, which ties the recording
/// to the dive's start. Every later one is that plus the sensor's own
/// elapsed time, which no clock correction moves and which is when the
/// reading was taken, not when the app came to handle it.
///
/// A class, since one is shared with the callback that hands samples over
/// one at a time.
public final class SampleClock {
    private var first: (sensor: TimeInterval, sinceStart: TimeInterval)?

    public init() {}

    /// Seconds since the recording started for a sample the sensor stamped
    /// [sensorTimestamp]. [sinceStart] is the wall clock's seconds since the
    /// start, used for the first sample only.
    public func seconds(sensorTimestamp: TimeInterval, sinceStart: TimeInterval) -> TimeInterval {
        guard let first else {
            self.first = (sensorTimestamp, sinceStart)
            return sinceStart
        }
        return first.sinceStart + (sensorTimestamp - first.sensor)
    }
}
