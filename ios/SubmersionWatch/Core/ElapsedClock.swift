import Foundation

/// A length of time as a stopwatch shows it: hours, minutes and seconds.
public enum ElapsedClock {
    /// [seconds] as "H:MM:SS", with as many hour digits as it needs. A
    /// negative or unreadable length is zero.
    public static func text(_ seconds: TimeInterval) -> String {
        let whole = seconds.isFinite && seconds > 0 ? Int(min(seconds, 359_999_999)) : 0
        return String(format: "%d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60)
    }
}
