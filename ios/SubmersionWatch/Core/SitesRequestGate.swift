import Foundation

/// When the watch may ask the phone for its site list.
///
/// A list is asked for once, so a state that arrives many times does not
/// queue a request each time. But a transfer can fail on the phone's side,
/// where nothing tells the watch, so a list that has still not come is
/// asked for again after [retryAfter].
public struct SitesRequestGate {
    /// How long to wait for a list before asking for it again.
    public static let retryAfter: TimeInterval = 600

    private var askedHash: String?
    private var askedAt: Date?

    public init() {}

    /// Whether to ask for the list with [hash] at [now]. Saying yes counts
    /// as having asked.
    public mutating func shouldAsk(for hash: String, now: Date) -> Bool {
        if askedHash == hash, let askedAt, now.timeIntervalSince(askedAt) < Self.retryAfter {
            return false
        }
        askedHash = hash
        askedAt = now
        return true
    }

    /// Lets the next list be asked for at once, whatever was asked before.
    public mutating func forget() {
        askedHash = nil
        askedAt = nil
    }
}
