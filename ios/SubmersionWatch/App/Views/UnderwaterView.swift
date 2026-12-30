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
                // Only while samples are really being written.
                if model.recording {
                    Image(systemName: "record.circle")
                        .foregroundStyle(.red)
                    Text(L.recording)
                }
                Spacer()
                if let dive = model.openDive {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(ElapsedClock.text(context.date.timeIntervalSince(dive.at)))
                            .monospacedDigit()
                    }
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            // The heading is what this screen is for: it takes the room,
            // and the button, used once, is kept small.
            HeadingReadout(
                reading: reading, trusted: trusted, bearing: model.setBearing, large: true
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Button(L.surfaced) { model.surface() }
                .buttonStyle(ActionButtonStyle())
                .disabled(model.waitingForFix)
        }
        .padding(.horizontal, 4)
    }
}
