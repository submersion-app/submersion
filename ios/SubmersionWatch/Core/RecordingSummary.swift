import Foundation

/// What a recording holds, in the few numbers a diver can read on the watch
/// after a dive.
public struct RecordingSummary: Equatable, Sendable {
    /// From the first sample to the last.
    public let durationSeconds: Double
    public let sampleCount: Int

    /// The longest time with no sample: how long the sensors were lost for.
    public let longestGapSeconds: Double

    /// The share of samples whose heading the compass rule trusts, 0 to 1.
    public let trustedHeadingShare: Double

    public init(
        durationSeconds: Double, sampleCount: Int, longestGapSeconds: Double,
        trustedHeadingShare: Double
    ) {
        self.durationSeconds = durationSeconds
        self.sampleCount = sampleCount
        self.longestGapSeconds = longestGapSeconds
        self.trustedHeadingShare = trustedHeadingShare
    }

    /// Summarises a samples file. A partial record at the end (the app
    /// stopped mid-write) is ignored.
    public static func read(_ data: Data) -> RecordingSummary {
        let count = data.count / RecordingSample.byteCount
        var first: Double?
        var previous = 0.0
        var longestGap = 0.0
        var trusted = 0
        for index in 0..<count {
            let start = data.startIndex + index * RecordingSample.byteCount
            guard
                let sample = RecordingSample(
                    bytes: data.subdata(in: start..<start + RecordingSample.byteCount))
            else { continue }
            let t = Double(sample.t)
            if first == nil {
                first = t
            } else {
                longestGap = max(longestGap, t - previous)
            }
            previous = t
            if headingIsTrusted(sample) { trusted += 1 }
        }
        guard let first, count > 0 else {
            return RecordingSummary(
                durationSeconds: 0, sampleCount: 0, longestGapSeconds: 0, trustedHeadingShare: 0)
        }
        return RecordingSummary(
            durationSeconds: previous - first, sampleCount: count, longestGapSeconds: longestGap,
            trustedHeadingShare: Double(trusted) / Double(count))
    }

    private static func headingIsTrusted(_ sample: RecordingSample) -> Bool {
        guard sample.heading >= 0 else { return false }
        let calibrated = sample.flags & RecordingSample.fieldCalibrated != 0
        let field = Double(
            (sample.mx * sample.mx + sample.my * sample.my + sample.mz * sample.mz).squareRoot())
        let reading = HeadingReading(
            magnetic: Double(sample.heading), accuracyDegrees: Double(sample.headingAccuracy),
            fieldMicrotesla: calibrated ? field : nil)
        return HeadingTrust.assess(reading) == .trusted
    }
}
