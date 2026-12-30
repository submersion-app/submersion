import Foundation

/// Somewhere, or some way, the compass can point.
public struct Target: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        /// Where the watch's last "Entered water" was tapped.
        case entryPoint
        case site
        case feature

        /// A site's bearing to shore: a heading to hold, with no place.
        case shoreBearing
    }

    public let id: String

    /// The site's or the feature's name. Empty for the entry point and for
    /// an unnamed feature, which the app names itself.
    public let name: String
    public let kind: Kind
    public let point: GeoPoint?
    public let magneticBearing: Double?

    /// The phone's type name of a feature, to label one that has no name.
    public let featureType: String?

    public init(
        id: String, name: String, kind: Kind, point: GeoPoint?, magneticBearing: Double? = nil,
        featureType: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.point = point
        self.magneticBearing = magneticBearing
        self.featureType = featureType
    }
}

public enum Targets {
    /// The targets to offer at [from]: the entry point first, then each
    /// site nearest first, followed by its bearing to shore and its map
    /// points. At most [limit].
    public static func nearest(
        catalog: SiteCatalog?, entryPoint: GeoPoint?, from: GeoPoint, limit: Int
    ) -> [Target] {
        var targets: [Target] = []
        if let entryPoint {
            targets.append(Target(id: "entry", name: "", kind: .entryPoint, point: entryPoint))
        }
        let byDistance = (catalog?.sites ?? [])
            .map { (site: $0, meters: Bearings.distanceMeters(from: from, to: $0.point)) }
            .sorted { ($0.meters, $0.site.id) < ($1.meters, $1.site.id) }
        for (site, _) in byDistance {
            if targets.count >= limit { break }
            targets.append(
                Target(id: "site:\(site.id)", name: site.name, kind: .site, point: site.point))
            if let bearing = site.shoreBearingDeg {
                targets.append(
                    Target(
                        id: "shore:\(site.id)", name: site.name, kind: .shoreBearing, point: nil,
                        magneticBearing: Bearings.normalize(bearing)))
            }
            for feature in site.features {
                targets.append(
                    Target(
                        id: "feature:\(feature.id)", name: feature.name, kind: .feature,
                        point: feature.point, featureType: feature.type))
            }
        }
        return Array(targets.prefix(limit))
    }

    /// The magnetic bearing to steer from [here] for [target]: its own
    /// heading when it is one, else the bearing to its place, turned from
    /// true to magnetic by [declination]. Nil for a place while the
    /// declination is not known (a watch with no compass, or before the
    /// first true heading): a true bearing would read as a magnetic one,
    /// off by as much as the declination.
    public static func magneticBearing(
        to target: Target, from here: GeoPoint, declination: Double?
    ) -> Double? {
        if let bearing = target.magneticBearing { return bearing }
        guard let point = target.point, let declination else { return nil }
        return Bearings.magnetic(
            fromTrue: Bearings.initialBearing(from: here, to: point), declination: declination)
    }

    /// How far to turn an arrow, clockwise from straight up, so it points
    /// along [bearing] as the watch is held: the short way round. Nil with
    /// no heading or one the compass does not trust, when an arrow drawn
    /// anyway would point somewhere with nothing behind it.
    public static func arrowTurn(toward bearing: Double, heading: HeadingReading?) -> Double? {
        guard let heading, HeadingTrust.assess(heading) == .trusted else { return nil }
        return Bearings.offCourse(heading: bearing, bearing: heading.magnetic)
    }
}
