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

    /// A no-fly time with no surfacing to count an interval from: the phone
    /// counts a dive toward the wait and gives no end for it.
    case noFlyOnly(NoFlyLine)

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
            if closedOnPhoneAt(state: state, open: open) == nil {
                return .inWater(since: open.at)
            }
        } else if let own = lastSurfaced, !own.isOfAnotherDiver(than: state.diverId) {
            // Another diver's surfacing, still on its way to the phone when
            // the watch changed hands, is not this diver's interval.
            let divingAgain = state.inWaterSince.map { $0 >= own.at } ?? false
            // With no dive open, the last entry is the one this surfacing
            // closed.
            let entry = lastEntered.flatMap { $0.at <= own.at ? $0 : nil }
            if !divingAgain && !phoneHas(own, entry: entry, state: state) {
                // Never shorter than a deadline the phone already gave.
                let estimate = max(
                    NoFlyEstimate.draftDeadline(surfacedAt: own.at, preset: state.noFlyPreset),
                    state.noFlyUntil ?? .distantPast)
                return surface(since: own.at, until: estimate, estimated: true, now: now)
            }
        }

        if let since = state.inWaterSince { return .inWater(since: since) }
        guard let surfacedAt = state.lastSurfacedAt else {
            // The wait is shown whether or not there is an interval to show
            // beside it: "ready to dive" must never hide a restriction.
            if let until = state.noFlyUntil, until > now {
                return .noFlyOnly(NoFlyLine(until: until, estimated: false))
            }
            return .idle
        }
        return surface(since: surfacedAt, until: state.noFlyUntil, estimated: false, now: now)
    }

    /// When the phone says the watch's [open] dive ended, or nil while the
    /// phone does not say so. It ended there only when the phone has no dive
    /// open and reports a surfacing after the watch's entry: Surfaced was
    /// tapped on the phone, or the dive's computer was downloaded.
    public static func closedOnPhoneAt(state: PhoneState?, open: Mark) -> Date? {
        guard let state, state.enabled, state.inWaterSince == nil, knows(state, of: open),
            let surfacedAt = state.lastSurfacedAt, surfacedAt >= open.at
        else { return nil }
        return surfacedAt
    }

    /// Whether [state] can say anything about the dive [entry] began: only
    /// if the phone worked it out after that entry, and for the same diver.
    /// An older state can still name a later surfacing, of an earlier dive
    /// whose computer's clock runs ahead of the real time, and that one is
    /// not this dive's. Nor is any surfacing of another diver, whom the
    /// watch was handed to with this dive still open.
    private static func knows(_ state: PhoneState, of entry: Mark) -> Bool {
        state.computedAt >= entry.at && !entry.isOfAnotherDiver(than: state.diverId)
    }

    /// The entry time of a dive that is open on the phone alone: the screen
    /// is in the water and the watch has no open entry of its own
    /// ([ownOpen]), because Entered water was tapped on the phone. The
    /// watch's button closes that dive too.
    public static func phonesOpenDive(status: SurfaceStatus, ownOpen: Mark?) -> Date? {
        guard ownOpen == nil, case .inWater(let since) = status else { return nil }
        return since
    }

    /// Whether the phone's state covers the dive the watch's [own]
    /// surfacing closed.
    ///
    /// With the dive's [entry] known, any surfacing the phone reports after
    /// it, in a state from after it, is that dive or a later one. A
    /// downloaded dive ends when the computer surfaced, which can be minutes
    /// before the tap, so the surfacing is not matched by the tap's own
    /// time. Without the entry, only a surfacing at about the tap's time is
    /// taken for it.
    private static func phoneHas(_ own: Mark, entry: Mark?, state: PhoneState) -> Bool {
        guard let surfacedAt = state.lastSurfacedAt else { return false }
        if let entry { return knows(state, of: entry) && surfacedAt >= entry.at }
        return state.computedAt >= own.at
            && surfacedAt >= own.at.addingTimeInterval(-sameSurfacing)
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
