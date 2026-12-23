import SwiftUI

/// The compass: the heading, and with a bearing set, how far off it the
/// diver is and the way back. Turning the Digital Crown sets the bearing.
struct CompassView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var location: LocationProvider
    @State private var crown = 0.0
    @State private var syncing = false

    var body: some View {
        let reading = location.heading
        let trusted = reading.map { HeadingTrust.assess($0) == .trusted } ?? false
        VStack(spacing: 2) {
            ZStack {
                CompassRing(heading: reading?.magnetic, bearing: model.setBearing, trusted: trusted)
                HeadingReadout(reading: reading, trusted: trusted, bearing: model.setBearing)
            }
            if model.setBearing == nil {
                Button(L.useCurrentHeading) { setBearing(reading?.magnetic) }
                    .font(.footnote)
                    .disabled(reading == nil)
            } else {
                Button(L.clearBearing) { model.setBearing = nil }
                    .font(.footnote)
            }
        }
        .focusable()
        .digitalCrownRotation(
            $crown, from: 0, through: 359, by: 1, sensitivity: .low, isContinuous: true,
            isHapticFeedbackEnabled: true
        )
        .onChange(of: crown) { _, value in
            // Only a turn of the crown sets the bearing, not the app moving
            // the crown's value to where the bearing already is.
            if syncing {
                syncing = false
                return
            }
            model.setBearing = Bearings.normalize(value.rounded())
        }
        .onAppear { sync(model.setBearing ?? reading?.magnetic.rounded() ?? 0) }
        // A bearing set elsewhere (a target's) moves the crown to it, so
        // the next click turns from there.
        .onChange(of: model.setBearing) { _, bearing in
            if let bearing { sync(bearing) }
        }
    }

    /// Moves the crown's value without that counting as a turn.
    private func sync(_ value: Double) {
        guard crown != value else { return }
        syncing = true
        crown = value
    }

    private func setBearing(_ heading: Double?) {
        guard let heading else { return }
        let whole = Bearings.normalize(heading.rounded())
        sync(whole)
        model.setBearing = whole
    }
}

/// The heading in digits with what the diver needs beside it. Shown on the
/// compass and, larger, underwater: it needs no input to be read.
struct HeadingReadout: View {
    let reading: HeadingReading?
    let trusted: Bool
    let bearing: Double?
    var large = false

    var body: some View {
        VStack(spacing: 0) {
            if let reading {
                Text(L.degrees(reading.magnetic))
                    .font(.system(size: large ? 52 : 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .opacity(trusted ? 1 : 0.45)
                if !trusted {
                    Label(L.compassUnreliable, systemImage: "exclamationmark.triangle")
                        .font(.caption2)
                        .foregroundStyle(.yellow)
                } else if let bearing {
                    Text(offCourse(reading.magnetic, bearing))
                        .font(large ? .body.weight(.semibold) : .caption.weight(.semibold))
                        .foregroundStyle(.teal)
                    Text(L.returnHeading(L.degrees(Bearings.reciprocal(bearing))))
                        .font(large ? .footnote : .caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text(L.cardinal(reading.magnetic))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(L.noHeading)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private func offCourse(_ heading: Double, _ bearing: Double) -> String {
        let off = Int(Bearings.offCourse(heading: heading, bearing: bearing).rounded())
        if off == 0 { return L.onCourse }
        return off > 0 ? L.degreesRight(off) : L.degreesLeft(-off)
    }
}
