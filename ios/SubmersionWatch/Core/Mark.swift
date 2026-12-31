import Foundation

/// A GPS fix from the watch.
public struct Fix: Codable, Equatable, Sendable {
    public let point: GeoPoint
    public let accuracyMeters: Double

    /// When the fix was taken, which can be a little before or after the
    /// tap it travels with.
    public let at: Date

    public init(point: GeoPoint, accuracyMeters: Double, at: Date) {
        self.point = point
        self.accuracyMeters = accuracyMeters
        self.at = at
    }
}

/// "Entered water" or "Surfaced", tapped on the watch.
public struct Mark: Codable, Equatable, Sendable, Identifiable {
    public enum Action: String, Codable, Sendable {
        case entered
        case surfaced
    }

    /// Made on the watch, so the phone can tell a mark delivered twice.
    public let id: String
    public let action: Action

    /// The moment of the tap.
    public let at: Date

    /// For a surfacing: the entry it belongs to, so the phone closes that
    /// dive and no other.
    public let enteredId: String?
    public let fix: Fix?

    /// How far the watch's clock was ahead of UTC at the tap, in seconds.
    /// A dive is logged in the clock time of where it happened, and the
    /// phone may only read the mark later, somewhere else. Nil on a mark
    /// stored before this was kept.
    public let utcOffsetSeconds: Int?

    /// The diver the watch belonged to when the dive began, as the phone's
    /// state named them. The mark is that diver's, whoever the watch has
    /// been handed to by the time it reaches the phone. Nil when the phone
    /// named none, and on a mark stored before this was kept.
    public let diverId: String?

    public init(
        id: String, action: Action, at: Date, enteredId: String?, fix: Fix?,
        utcOffsetSeconds: Int? = nil, diverId: String? = nil
    ) {
        self.id = id
        self.action = action
        self.at = at
        self.enteredId = enteredId
        self.fix = fix
        self.utcOffsetSeconds = utcOffsetSeconds
        self.diverId = diverId
    }

    /// Whether the mark is some other diver's than [diverId]: both name a
    /// diver, and not the same one. A mark or a state that names none
    /// cannot be told apart, so the mark is then taken as that diver's.
    public func isOfAnotherDiver(than diverId: String?) -> Bool {
        guard let mine = self.diverId, let diverId else { return false }
        return mine != diverId
    }

    /// The mark as the phone reads it (wire format 1): instants as whole
    /// milliseconds since 1970, a position only when there is a fix, and
    /// the zone of the tap and the dive's diver when they are known.
    public func wireJSON() -> String {
        var map: [String: Any] = [
            "v": 1,
            "id": id,
            "action": action.rawValue,
            "at": Self.milliseconds(at),
        ]
        if let enteredId { map["enteredId"] = enteredId }
        if let utcOffsetSeconds { map["utcOffsetS"] = utcOffsetSeconds }
        if let diverId { map["diverId"] = diverId }
        if let fix {
            map["lat"] = fix.point.lat
            map["lon"] = fix.point.lon
            map["accuracyM"] = fix.accuracyMeters
            map["fixAt"] = Self.milliseconds(fix.at)
        }
        let data = try? JSONSerialization.data(withJSONObject: map, options: [.sortedKeys])
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    private static func milliseconds(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }
}
