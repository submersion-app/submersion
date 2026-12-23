import Foundation

/// The no-fly line: when it ends, and whether the watch worked it out
/// itself because the phone has not answered yet.
public struct NoFlyLine: Equatable, Sendable {
    public let until: Date
    public let estimated: Bool

    public init(until: Date, estimated: Bool) {
        self.until = until
        self.estimated = estimated
    }
}

/// What the watch's first screen shows.
public enum SurfaceStatus: Equatable, Sendable {
    /// The phone has not sent a state, or the link is switched off there.
    case notLinked
    case inWater(since: Date)

    /// On the surface since [since]. A nil [noFly] is "OK to fly".
    case surface(since: Date, noFly: NoFlyLine?)

    /// No dive in the last two days and nothing to count down.
    case idle

    /// How long after a surfacing, with no deadline left, the screen stops
    /// showing it: the phone's own no-fly lookback.
    static let idleAfter: TimeInterval = 48 * 3600

    /// The phone stores a dive's times in whole seconds, so its surfacing
    /// can sit a little before the watch's tap.
    static let sameSurfacing: TimeInterval = 120

    /// Works out the screen from the phone's last state and the watch's own
    /// last marks.
    ///
    /// The phone pushes a state for many reasons, so a state computed after
    /// a tap is no proof the phone has that mark: it may still be queued.
    /// The watch's own mark stands until the phone's state shows the same
    /// dive, or a later one.
    public static func resolve(
        state: PhoneState?, lastEntered: Mark?, lastSurfaced: Mark?, now: Date
    ) -> SurfaceStatus {
        guard let state, state.enabled else { return .notLinked }

        if let open = openDive(lastEntered, lastSurfaced) {
            // Closed from the phone only when it reports a surfacing after
            // the watch's entry.
            let closedOnPhone =
                state.inWaterSince == nil
                && (state.lastSurfacedAt.map { $0 >= open.at } ?? false)
            if !closedOnPhone { return .inWater(since: open.at) }
        } else if let own = lastSurfaced {
            let divingAgain = state.inWaterSince.map { $0 >= own.at } ?? false
            let phoneHasIt =
                state.computedAt >= own.at
                && (state.lastSurfacedAt.map { $0 >= own.at.addingTimeInterval(-sameSurfacing) }
                    ?? false)
            if !divingAgain && !phoneHasIt {
                // Never shorter than a deadline the phone already gave.
                let estimate = max(
                    NoFlyEstimate.draftDeadline(surfacedAt: own.at, preset: state.noFlyPreset),
                    state.noFlyUntil ?? .distantPast)
                return surface(since: own.at, until: estimate, estimated: true, now: now)
            }
        }

        if let since = state.inWaterSince { return .inWater(since: since) }
        guard let surfacedAt = state.lastSurfacedAt else { return .idle }
        return surface(since: surfacedAt, until: state.noFlyUntil, estimated: false, now: now)
    }

    /// The watch's entry with no surfacing after it.
    private static func openDive(_ entered: Mark?, _ surfaced: Mark?) -> Mark? {
        guard let entered else { return nil }
        if let surfaced, surfaced.at >= entered.at { return nil }
        return entered
    }

    private static func surface(
        since: Date, until: Date?, estimated: Bool, now: Date
    ) -> SurfaceStatus {
        let line = until.flatMap { $0 > now ? NoFlyLine(until: $0, estimated: estimated) : nil }
        if line == nil && now.timeIntervalSince(since) > idleAfter { return .idle }
        return .surface(since: since, noFly: line)
    }
}
