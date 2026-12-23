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
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private var duration: String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .positional
        formatter.zeroFormattingBehavior = .pad
        return formatter.string(from: summary.durationSeconds) ?? ""
    }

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
