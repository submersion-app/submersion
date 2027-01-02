import SwiftUI

/// What the recording of the dive that just ended holds: enough to see at
/// a glance whether the sensors ran for the whole dive.
struct RecordingSummaryView: View {
    let summary: RecordingSummary
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(L.diveRecorded)
                    .font(.headline)
                row(L.recorded, duration)
                row(L.longestGap, L.seconds(
                        String(format: "%.1f", locale: .current, summary.longestGapSeconds)))
                row(
                    L.headingTrusted,
                    L.percent(Int((summary.trustedHeadingShare * 100).rounded())))
                Button(L.done, action: onDone)
                    .buttonStyle(ActionButtonStyle())
            }
            .padding(.horizontal, 8)
        }
    }

    /// As the app's other clocks read.
    private var duration: String { ElapsedClock.text(summary.durationSeconds) }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
        }
    }
}
