import Foundation

/// A position on the Earth, in decimal degrees.
public struct GeoPoint: Codable, Equatable, Sendable {
    public let lat: Double
    public let lon: Double

    public init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }
}

/// Compass arithmetic for the watch. Every angle is in degrees.
public enum Bearings {
    /// The mean Earth radius the phone's `geo_math.dart` uses, so a distance
    /// reads the same on both.
    static let earthRadiusMeters = 6_371_000.0

    /// [degrees] held on the compass: from 0 up to, but not including, 360.
    public static func normalize(_ degrees: Double) -> Double {
        let wrapped = degrees.truncatingRemainder(dividingBy: 360)
        let held = wrapped < 0 ? wrapped + 360 : wrapped
        // A tiny negative number plus 360 rounds to 360 itself.
        return held >= 360 ? 0 : held
    }

    /// [degrees] as the whole number a compass shows, from 0 to 359: 359.7
    /// is 0, not 360.
    public static func wholeDegrees(_ degrees: Double) -> Double {
        normalize(degrees.rounded())
    }

    /// The bearing after the Digital Crown moved from [old] to [value]:
    /// [running] plus the size of that move, the short way round.
    ///
    /// Only how far the crown moved is used, never where it stands. The
    /// crown reports fractions of a degree while it turns and a whole
    /// number once it rests, and the system writes its own value over one
    /// the app sets during a turn, so the app cannot place the crown where
    /// the bearing is. The fraction is kept in [running]; the bearing shown
    /// is its whole degree.
    public static func afterCrownTurn(
        from old: Double, to value: Double, running: Double
    ) -> Double {
        normalize(running + offCourse(heading: value, bearing: old))
    }

    /// The way back along [degrees].
    public static func reciprocal(_ degrees: Double) -> Double {
        normalize(degrees + 180)
    }

    /// How far [heading] is off [bearing], the short way round: positive to
    /// the right of the bearing, negative to the left. Dead astern is 180.
    public static func offCourse(heading: Double, bearing: Double) -> Double {
        let difference = normalize(heading - bearing)
        return difference > 180 ? difference - 360 : difference
    }

    /// The true bearing to steer at [from] to reach [to] by the shortest
    /// path. North when the two are the same point.
    public static func initialBearing(from: GeoPoint, to: GeoPoint) -> Double {
        if from == to { return 0 }
        let phi1 = radians(from.lat)
        let phi2 = radians(to.lat)
        let deltaLambda = radians(to.lon - from.lon)
        let y = sin(deltaLambda) * cos(phi2)
        let x = cos(phi1) * sin(phi2) - sin(phi1) * cos(phi2) * cos(deltaLambda)
        return normalize(atan2(y, x) * 180 / .pi)
    }

    /// The great-circle distance between two points (haversine).
    public static func distanceMeters(from: GeoPoint, to: GeoPoint) -> Double {
        let phi1 = radians(from.lat)
        let phi2 = radians(to.lat)
        let deltaPhi = radians(to.lat - from.lat)
        let deltaLambda = radians(to.lon - from.lon)
        let a =
            sin(deltaPhi / 2) * sin(deltaPhi / 2)
            + cos(phi1) * cos(phi2) * sin(deltaLambda / 2) * sin(deltaLambda / 2)
        return earthRadiusMeters * 2 * atan2(sqrt(a), sqrt(1 - a))
    }

    /// A true bearing as a compass reads it. [declination] is how far
    /// magnetic north lies east of true north; west is negative.
    public static func magnetic(fromTrue degrees: Double, declination: Double) -> Double {
        normalize(degrees - declination)
    }

    /// Which of the eight compass points [degrees] falls on: 0 is north,
    /// then clockwise to 7, north-west.
    public static func cardinalIndex(_ degrees: Double) -> Int {
        Int(normalize(normalize(degrees) + 22.5) / 45)
    }

    private static func radians(_ degrees: Double) -> Double {
        degrees * .pi / 180
    }
}
