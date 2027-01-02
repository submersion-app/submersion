import Foundation

/// The diver's no-fly preset, as the phone names it.
public enum NoFlyPreset: String, Sendable {
    case standard
    case strict
}

/// The diver's clock format, as the phone names it.
public enum TimeFormat: String, Sendable {
    case h12
    case h24
}

/// What the phone last told the watch about the diver it is bound to
/// (wire format 1). Every instant is a true instant, not wall clock digits.
public struct PhoneState: Equatable, Sendable {
    /// False when the link is switched off on the phone.
    public let enabled: Bool
    public let diverName: String

    /// Which diver the state is about, so the watch can tell when it has
    /// been handed to another. Nil from a phone that does not send it.
    public let diverId: String?

    /// When the phone worked these values out.
    public let computedAt: Date

    /// The entry of the dive open on the phone, if one is.
    public let inWaterSince: Date?
    public let lastSurfacedAt: Date?
    public let noFlyUntil: Date?
    public let noFlyCategory: String?
    public let noFlyPreset: NoFlyPreset
    public let distanceUnit: DistanceUnit
    public let timeFormat: TimeFormat

    /// The hash of the site list the phone holds, to notice a stale copy.
    public let sitesHash: String

    public init(
        enabled: Bool, diverName: String, computedAt: Date, inWaterSince: Date?,
        lastSurfacedAt: Date?, noFlyUntil: Date?, noFlyCategory: String?, noFlyPreset: NoFlyPreset,
        distanceUnit: DistanceUnit, timeFormat: TimeFormat, sitesHash: String,
        diverId: String? = nil
    ) {
        self.enabled = enabled
        self.diverName = diverName
        self.diverId = diverId
        self.computedAt = computedAt
        self.inWaterSince = inWaterSince
        self.lastSurfacedAt = lastSurfacedAt
        self.noFlyUntil = noFlyUntil
        self.noFlyCategory = noFlyCategory
        self.noFlyPreset = noFlyPreset
        self.distanceUnit = distanceUnit
        self.timeFormat = timeFormat
        self.sitesHash = sitesHash
    }

    /// The format this build reads. A state in another format is not
    /// guessed at.
    public static let wireVersion = 1

    /// Reads the phone's JSON. Nil when it is not format 1 or lacks what
    /// every state has; a choice this build does not know falls back to the
    /// phone's own default instead of losing the whole state.
    public static func decode(_ json: String) -> PhoneState? {
        guard
            let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)),
            let map = object as? [String: Any],
            (map["v"] as? Int) == wireVersion,
            let enabled = map["enabled"] as? Bool,
            let computedAt = instant(map["computedAt"])
        else { return nil }
        return PhoneState(
            enabled: enabled,
            diverName: map["diverName"] as? String ?? "",
            computedAt: computedAt,
            inWaterSince: instant(map["inWaterSince"]),
            lastSurfacedAt: instant(map["lastSurfacedAt"]),
            noFlyUntil: instant(map["noFlyUntil"]),
            noFlyCategory: map["noFlyCategory"] as? String,
            noFlyPreset: (map["noFlyPreset"] as? String).flatMap(NoFlyPreset.init) ?? .standard,
            distanceUnit: (map["distanceUnit"] as? String).flatMap(DistanceUnit.init)
                ?? .kilometers,
            timeFormat: (map["timeFormat"] as? String).flatMap(TimeFormat.init) ?? .h24,
            sitesHash: map["sitesHash"] as? String ?? "",
            diverId: map["diverId"] as? String)
    }

    /// Whether this state is about a different diver from [previous]: the
    /// link was moved on the phone. False when either names no diver, since
    /// there is then nothing to compare.
    public func isForAnotherDiver(than previous: PhoneState?) -> Bool {
        guard let mine = diverId, let theirs = previous?.diverId else { return false }
        return mine != theirs
    }

    /// Whether [catalog] is the site list this state tells the watch to
    /// hold. Any other is one still on its way from before, or the last
    /// diver's: lists and states travel apart and can arrive in any order.
    public func names(_ catalog: SiteCatalog?) -> Bool {
        guard enabled, let catalog else { return false }
        return catalog.hash == sitesHash
    }

    /// An instant sent as whole seconds since 1970.
    private static func instant(_ value: Any?) -> Date? {
        guard let seconds = (value as? NSNumber)?.doubleValue, seconds.isFinite else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }
}
