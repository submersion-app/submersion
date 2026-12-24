import Foundation

/// The diver's unit for a distance over ground, as the phone names it.
public enum DistanceUnit: String, Codable, Sendable {
    case kilometers
    case miles
}

/// A distance ready to show: its digits, and which unit label goes beside
/// them. The label itself is a translated string in the app.
public struct DistanceText: Equatable, Sendable {
    public enum Unit: Equatable, Sendable {
        case m
        case km
        case ft
        case mi
    }

    public let value: String
    public let unit: Unit

    public init(value: String, unit: Unit) {
        self.value = value
        self.unit = unit
    }
}

/// Distances as the phone shows them (`UnitFormatter.formatGeoDistance`):
/// metres up to a kilometre, feet up to a mile, then kilometres or miles
/// with one decimal below ten.
public enum DistanceDisplay {
    static let metersPerMile = 1609.344
    static let feetPerMeter = 3.28084

    public static func text(
        meters: Double, unit: DistanceUnit, locale: Locale = .current
    ) -> DistanceText {
        let distance = meters.isFinite && meters > 0 ? meters : 0
        switch unit {
        case .kilometers:
            if distance < 1000 {
                return DistanceText(value: whole(distance, locale), unit: .m)
            }
            return DistanceText(value: large(distance / 1000, locale), unit: .km)
        case .miles:
            let miles = distance / metersPerMile
            if miles < 1 {
                return DistanceText(value: whole(distance * feetPerMeter, locale), unit: .ft)
            }
            return DistanceText(value: large(miles, locale), unit: .mi)
        }
    }

    private static func large(_ value: Double, _ locale: Locale) -> String {
        value < 10 ? format(value, fractionDigits: 1, locale) : whole(value, locale)
    }

    private static func whole(_ value: Double, _ locale: Locale) -> String {
        format(value, fractionDigits: 0, locale)
    }

    private static func format(_ value: Double, fractionDigits: Int, _ locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        formatter.roundingMode = .halfUp
        return formatter.string(from: NSNumber(value: value)) ?? "0"
    }
}
