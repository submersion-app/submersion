import Foundation

/// A point a diver placed on a site's map: a mooring, an entry, a wreck.
public struct SiteFeature: Equatable, Sendable {
    public let id: String

    /// May be empty: the app then shows the feature's type.
    public let name: String

    /// The phone's feature type name ("mooring", "wreck", ...).
    public let type: String
    public let point: GeoPoint

    public init(id: String, name: String, type: String, point: GeoPoint) {
        self.id = id
        self.name = name
        self.type = type
        self.point = point
    }
}

/// A dive site with a position.
public struct Site: Equatable, Sendable {
    public let id: String
    public let name: String
    public let point: GeoPoint

    /// Magnetic degrees from the water back to shore, if the diver set one.
    public let shoreBearingDeg: Double?
    public let features: [SiteFeature]

    public init(
        id: String, name: String, point: GeoPoint, shoreBearingDeg: Double?,
        features: [SiteFeature]
    ) {
        self.id = id
        self.name = name
        self.point = point
        self.shoreBearingDeg = shoreBearingDeg
        self.features = features
    }
}

/// The bound diver's sites, as the phone sends them (wire format 1).
public struct SiteCatalog: Equatable, Sendable {
    public let hash: String
    public let sites: [Site]

    public init(hash: String, sites: [Site]) {
        self.hash = hash
        self.sites = sites
    }

    /// Reads the phone's JSON. Nil when it is not format 1. A site or a
    /// feature that lacks an id or a position is left out, so one bad row
    /// does not lose the list.
    public static func decode(_ data: Data) -> SiteCatalog? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data),
            let map = object as? [String: Any],
            (map["v"] as? Int) == PhoneState.wireVersion,
            let rows = map["sites"] as? [[String: Any]]
        else { return nil }
        return SiteCatalog(hash: map["hash"] as? String ?? "", sites: rows.compactMap(site))
    }

    private static func site(_ row: [String: Any]) -> Site? {
        guard let id = row["id"] as? String, let point = point(row) else { return nil }
        let features = (row["features"] as? [[String: Any]] ?? []).compactMap(feature)
        return Site(
            id: id, name: row["name"] as? String ?? "", point: point,
            shoreBearingDeg: number(row["shoreBearingDeg"]), features: features)
    }

    private static func feature(_ row: [String: Any]) -> SiteFeature? {
        guard let id = row["id"] as? String, let point = point(row) else { return nil }
        return SiteFeature(
            id: id, name: row["name"] as? String ?? "", type: row["type"] as? String ?? "",
            point: point)
    }

    private static func point(_ row: [String: Any]) -> GeoPoint? {
        guard let lat = number(row["lat"]), let lon = number(row["lon"]) else { return nil }
        return GeoPoint(lat: lat, lon: lon)
    }

    /// A JSON number. A JSON true or false is an NSNumber too, and a plain
    /// `is Bool` also matches the numbers 0 and 1, so the check is on the
    /// boxed type.
    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
            return nil
        }
        return number.doubleValue.isFinite ? number.doubleValue : nil
    }
}
