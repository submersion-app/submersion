import Foundation

/// The watch's own no-fly estimate, for the time between a dive marked on
/// the watch and the phone's answer.
public enum NoFlyEstimate {
    /// A dive marked on the watch is a draft, and the phone counts every
    /// draft as a decompression dive until its readings arrive: 24 hours on
    /// the standard preset and 48 on strict (`NoFlyService.intervalFor`).
    public static func draftDeadline(surfacedAt: Date, preset: NoFlyPreset) -> Date {
        let hours: Double = preset == .strict ? 48 : 24
        return surfacedAt.addingTimeInterval(hours * 3600)
    }
}
