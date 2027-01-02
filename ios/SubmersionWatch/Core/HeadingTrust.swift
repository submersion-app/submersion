import Foundation

/// One reading of the watch's compass.
public struct HeadingReading: Equatable, Sendable {
    /// Degrees from magnetic north.
    public let magnetic: Double

    /// How far off the system says the heading may be, in degrees. Negative
    /// when the system has no valid heading.
    public let accuracyDegrees: Double

    /// The strength of the magnetic field the watch measures, in
    /// microtesla, or nil when it is not known.
    public let fieldMicrotesla: Double?

    public init(magnetic: Double, accuracyDegrees: Double, fieldMicrotesla: Double?) {
        self.magnetic = magnetic
        self.accuracyDegrees = accuracyDegrees
        self.fieldMicrotesla = fieldMicrotesla
    }
}

/// Whether a compass reading can be shown as a confident number.
public enum HeadingTrust: Equatable, Sendable {
    case trusted
    case unreliable

    /// The widest accuracy still shown as a confident heading.
    public static let maxAccuracyDegrees = 20.0

    /// The Earth's field is about 25 to 65 microtesla at the surface. A
    /// reading outside this wider band means something magnetic is close: a
    /// torch, a scooter motor, a dive computer on the same arm.
    public static let earthFieldMicrotesla = 20.0...70.0

    public static func assess(_ reading: HeadingReading) -> HeadingTrust {
        let accuracy = reading.accuracyDegrees
        guard accuracy.isFinite, accuracy >= 0, accuracy <= maxAccuracyDegrees else {
            return .unreliable
        }
        if let field = reading.fieldMicrotesla {
            guard field.isFinite, earthFieldMicrotesla.contains(field) else {
                return .unreliable
            }
        }
        return .trusted
    }
}
