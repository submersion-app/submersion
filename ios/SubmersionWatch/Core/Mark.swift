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

    public init(id: String, action: Action, at: Date, enteredId: String?, fix: Fix?) {
        self.id = id
        self.action = action
        self.at = at
        self.enteredId = enteredId
        self.fix = fix
    }

    /// The mark as the phone reads it (wire format 1): instants as whole
    /// milliseconds since 1970, and a position only when there is a fix.
    public func wireJSON() -> String {
        var map: [String: Any] = [
            "v": 1,
            "id": id,
            "action": action.rawValue,
            "at": Self.milliseconds(at),
        ]
        if let enteredId { map["enteredId"] = enteredId }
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
