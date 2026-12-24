import Foundation

/// Every string the watch app shows, in one place. Each key is the English
/// text and is translated in Localizable.xcstrings;
/// test/platform/ios_watch_strings_test.dart fails when a key here has no
/// translation there. Keys with a number or a name are format strings.
enum L {
    // Between dives
    static let surfaceInterval = String(localized: "Surface interval")
    static let inTheWater = String(localized: "In the water")
    static let noFly = String(localized: "No-fly")
    static let okToFly = String(localized: "OK to fly")
    static let estimated = String(localized: "Estimated")
    static let guideline = String(localized: "A guideline, not a dive computer")
    static let enteredWater = String(localized: "Entered water")
    static let surfaced = String(localized: "Surfaced")
    static let gettingPosition = String(localized: "Getting position")
    static let readyToDive = String(localized: "Ready to dive")
    static let notLinkedTitle = String(localized: "Not set up")
    static let notLinkedBody = String(
        localized: "Open Submersion on your iPhone and turn on Use with Apple Watch in Settings.")

    // Compass
    static let useCurrentHeading = String(localized: "Use current heading")
    static let clearBearing = String(localized: "Clear bearing")
    static let onCourse = String(localized: "On course")
    static let compassUnreliable = String(localized: "Compass unreliable")
    static let noHeading = String(localized: "No heading")
    // `%lld` reads 64 bits, and `Int` is 32 on most watches (arm64_32), so
    // a whole number is always handed over as an `Int64`.
    static func degreesRight(_ degrees: Int) -> String {
        String(format: String(localized: "%lld° right"), Int64(degrees))
    }
    static func degreesLeft(_ degrees: Int) -> String {
        String(format: String(localized: "%lld° left"), Int64(degrees))
    }
    static func returnHeading(_ degrees: String) -> String {
        String(format: String(localized: "Return %@"), degrees)
    }

    // Compass points, clockwise from north.
    static let cardinals = [
        String(localized: "N"), String(localized: "NE"), String(localized: "E"),
        String(localized: "SE"), String(localized: "S"), String(localized: "SW"),
        String(localized: "W"), String(localized: "NW"),
    ]

    // Targets
    static let targets = String(localized: "Targets")
    static let entryPoint = String(localized: "Entry point")
    static let toShore = String(localized: "To shore")
    static let holdThisBearing = String(localized: "Hold this bearing")
    static let noPosition = String(localized: "Waiting for a position")
    static let noPositionBody = String(
        localized: "Targets need GPS, which works on the surface only.")
    static let noTargets = String(localized: "No sites yet")
    static let noTargetsBody = String(
        localized: "Sites with a position in Submersion on your iPhone appear here.")
    static let unitMeters = String(localized: "m")
    static let unitKilometers = String(localized: "km")
    static let unitFeet = String(localized: "ft")
    static let unitMiles = String(localized: "mi")

    // Map points
    static let featureMooring = String(localized: "Mooring")
    static let featureWreck = String(localized: "Wreck")
    static let featureEntry = String(localized: "Entry point")
    static let featureExit = String(localized: "Exit point")
    static let featureSwimThrough = String(localized: "Swim-through")
    static let featureHazard = String(localized: "Hazard")
    static let featureCurrent = String(localized: "Current")
    static let featureOther = String(localized: "Map point")

    // Underwater and recording
    static let recording = String(localized: "Recording")
    static let diveRecorded = String(localized: "Dive recorded")
    static let recorded = String(localized: "Recorded")
    static let longestGap = String(localized: "Longest gap")
    static let headingTrusted = String(localized: "Heading trusted")
    static let done = String(localized: "Done")
    static func seconds(_ value: String) -> String {
        String(format: String(localized: "%@ s"), value)
    }
    static func percent(_ value: Int) -> String {
        String(format: String(localized: "%lld%%"), Int64(value))
    }

    // Settings and notices
    static let settings = String(localized: "Settings")
    static let underwaterMode = String(localized: "Underwater mode")
    static let experimental = String(localized: "Experimental")
    static let underwaterModeBody = String(
        localized:
            "Keeps the compass on screen and records the watch's motion during a dive. Not yet tested at depth."
    )
    static let recordings = String(localized: "Recordings")
    static func forDiver(_ name: String) -> String {
        String(format: String(localized: "For: %@"), name)
    }
    static let navigationAidTitle = String(localized: "A navigation aid")
    static let navigationAidBody = String(
        localized:
            "Submersion on your watch shows a compass and dive timers. It is not a dive computer: it does not track depth, decompression or gas. Always dive with one."
    )
    static let shallowWaterTitle = String(localized: "Shallow water only")
    static let shallowWaterBody = String(
        localized:
            "Apple rates this watch for shallow water, not for scuba diving. Only Apple Watch Ultra is rated for diving."
    )
    static let ok = String(localized: "OK")

    static func unit(_ unit: DistanceText.Unit) -> String {
        switch unit {
        case .m: return unitMeters
        case .km: return unitKilometers
        case .ft: return unitFeet
        case .mi: return unitMiles
        }
    }

    static func feature(type: String) -> String {
        switch type {
        case "mooring": return featureMooring
        case "wreck": return featureWreck
        case "entry": return featureEntry
        case "exit": return featureExit
        case "swimThrough": return featureSwimThrough
        case "hazard": return featureHazard
        case "current": return featureCurrent
        default: return featureOther
        }
    }

    /// A bearing as a diver writes and says it: three digits.
    static func degrees(_ value: Double) -> String {
        let whole = Int(Bearings.normalize(value).rounded()) % 360
        return String(format: "%03d°", whole)
    }

    static func cardinal(_ degrees: Double) -> String {
        cardinals[Bearings.cardinalIndex(degrees)]
    }
}
