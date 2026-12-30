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
            // The digits are sized from the ring, which is as large as the
            // watch allows: a fixed size ran over the ring's marks on a
            // small watch. The way back goes under the ring: three lines
            // do not fit inside it.
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                ZStack {
                    CompassRing(
                        heading: reading?.magnetic, bearing: model.setBearing, trusted: trusted)
                    HeadingReadout(
                        reading: reading, trusted: trusted, bearing: model.setBearing,
                        headingSize: side * 0.28, showsReturn: false, spellsOutWarning: false
                    )
                    .frame(width: side * 0.58)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.top, 6)
            // Under the ring, at the screen's full width: the warning first,
            // since a way back worked out from a bad reading is no use.
            if reading != nil, !trusted {
                Label(L.compassUnreliable, systemImage: "exclamationmark.triangle")
                    .font(.caption2)
                    .foregroundStyle(.yellow)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else if let bearing = model.setBearing {
                Text(L.returnHeading(L.degrees(Bearings.reciprocal(bearing))))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Group {
                if model.setBearing == nil {
                    Button(L.useCurrentHeading) { setBearing(reading?.magnetic) }
                        .disabled(reading == nil)
                } else {
                    Button(L.clearBearing) { model.setBearing = nil }
                }
            }
            .buttonStyle(ActionButtonStyle(prominent: false))
        }
        .padding(.horizontal, 4)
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
            model.setBearing = Bearings.wholeDegrees(value)
        }
        .onAppear { sync(model.setBearing ?? reading?.magnetic ?? 0) }
        // A bearing set elsewhere (a target's) moves the crown to it, so
        // the next click turns from there.
        .onChange(of: model.setBearing) { _, bearing in
            if let bearing { sync(bearing) }
        }
    }

    /// Moves the crown to [degrees] without that counting as a turn. The
    /// value is held to the crown's own range, 0 to 359: a heading of 359.7
    /// rounds to 360, which the crown would be pulled back from, and that
    /// correction would arrive as a turn nobody made.
    private func sync(_ degrees: Double) {
        let value = Bearings.wholeDegrees(degrees)
        guard crown != value else { return }
        syncing = true
        crown = value
    }

    private func setBearing(_ heading: Double?) {
        guard let heading else { return }
        let whole = Bearings.wholeDegrees(heading)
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

    /// The size of the heading's digits, where the screen works it out
    /// from the room it has. Nil is the size for [large] or not.
    var headingSize: CGFloat?

    /// Whether the way back is shown under the off-course line. Off where
    /// the screen shows it somewhere else.
    var showsReturn = true

    /// Whether an unreliable reading is said in words here. Off where there
    /// is only room for the sign and the screen says it somewhere else.
    var spellsOutWarning = true

    var body: some View {
        VStack(spacing: 0) {
            if let reading {
                Text(L.degrees(reading.magnetic))
                    .font(
                        .system(
                            size: headingSize ?? (large ? 52 : 34), weight: .semibold,
                            design: .rounded))
                    .monospacedDigit()
                    .opacity(trusted ? 1 : 0.45)
                if !trusted {
                    if spellsOutWarning {
                        Label(L.compassUnreliable, systemImage: "exclamationmark.triangle")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                    } else {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .accessibilityLabel(L.compassUnreliable)
                    }
                } else if let bearing {
                    Text(offCourse(reading.magnetic, bearing))
                        .font(large ? .body.weight(.semibold) : .caption.weight(.semibold))
                        .foregroundStyle(.teal)
                    if showsReturn {
                        Text(L.returnHeading(L.degrees(Bearings.reciprocal(bearing))))
                            .font(large ? .footnote : .caption2)
                            .foregroundStyle(.secondary)
                    }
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
