import SwiftUI

/// Between dives: the surface interval, the no-fly time, and the one button
/// that marks a dive.
struct SurfaceView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 4) {
            statusBlock
            Spacer(minLength: 2)
            if model.waitingForFix {
                HStack(spacing: 6) {
                    ProgressView()
                        .frame(width: 20, height: 20)
                    Text(L.gettingPosition)
                        .font(.footnote)
                }
            } else {
                Button(model.openDive == nil ? L.enteredWater : L.surfaced) {
                    if model.openDive == nil {
                        model.enterWater()
                    } else {
                        model.surface()
                    }
                }
                .buttonStyle(.borderedProminent)
                // A dive already open can always be closed, link or not.
                .disabled(!model.isLinked && model.openDive == nil)
            }
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var statusBlock: some View {
        switch model.status {
        case .notLinked:
            Text(L.notLinkedTitle)
                .font(.headline)
            Text(L.notLinkedBody)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
        case .inWater(let since):
            caption(L.inTheWater)
            timer(since)
        case .surface(let since, let noFly):
            caption(L.surfaceInterval)
            timer(since)
            noFlyLine(noFly)
        case .idle:
            Image(systemName: "water.waves")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(L.readyToDive)
                .font(.headline)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    /// Ticks on its own from [since], with no work from the app.
    private func timer(_ since: Date) -> some View {
        Text(since, style: .timer)
            .font(.system(size: 38, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }

    @ViewBuilder
    private func noFlyLine(_ line: NoFlyLine?) -> some View {
        if let line {
            // Never colour alone: the icon and the words carry it too.
            HStack(spacing: 4) {
                Image(systemName: "airplane")
                Text(L.noFly)
                Text(line.until, style: .timer)
                    .monospacedDigit()
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.orange)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            if line.estimated {
                // The watch's own figure, until the phone answers.
                Text(L.estimated)
                    .font(.caption2.weight(.semibold))
            }
            Text(L.guideline)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
        } else {
            Label(L.okToFly, systemImage: "airplane")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.green)
        }
    }
}
