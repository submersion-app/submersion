import SwiftUI

/// The one screen of a dive in underwater mode. It needs no touch to be
/// read: the heading, how far off the set bearing, the way back and the
/// time in the water are all shown at once. Water Lock keeps the screen
/// from reading the water as taps; the diver unlocks it to tap Surfaced.
struct UnderwaterView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var location: LocationProvider

    var body: some View {
        let reading = location.heading
        let trusted = reading.map { HeadingTrust.assess($0) == .trusted } ?? false
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "record.circle")
                    .foregroundStyle(.red)
                Text(L.recording)
                Spacer()
                if let dive = model.openDive {
                    Text(dive.at, style: .timer)
                        .monospacedDigit()
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HeadingReadout(
                reading: reading, trusted: trusted, bearing: model.setBearing, large: true)
            Spacer(minLength: 0)
            Button(L.surfaced) { model.surface() }
                .disabled(model.waitingForFix)
        }
        .padding(.horizontal, 4)
    }
}
