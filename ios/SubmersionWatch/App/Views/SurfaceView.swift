import SwiftUI

/// Between dives: the surface interval, the no-fly time, and the one button
/// that marks a dive.
struct SurfaceView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 4) {
            // The clocks are worked out here each second from the stored
            // instants: the system's own timer text reserves room for far
            // more digits than it shows and is shrunk to fit, and it counts
            // up again once a countdown has passed zero.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 4) { statusBlock(now: context.date) }
            }
            Spacer(minLength: 2)
            if model.waitingForFix {
                HStack(spacing: 6) {
                    ProgressView()
                        .frame(width: 20, height: 20)
                    Text(L.gettingPosition)
                        .font(.footnote)
                }
            } else {
                // Surfaced for any dive the screen shows as open, one
                // opened on the phone included.
                Button(model.diveIsOpen ? L.surfaced : L.enteredWater) {
                    if model.diveIsOpen {
                        model.surface()
                    } else {
                        model.enterWater()
                    }
                }
                .buttonStyle(ActionButtonStyle())
                // A dive already open can always be closed, link or not.
                .disabled(!model.isLinked && !model.diveIsOpen)
            }
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private func statusBlock(now: Date) -> some View {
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
            clock(now.timeIntervalSince(since))
        case .surface(let since, let noFly):
            caption(L.surfaceInterval)
            clock(now.timeIntervalSince(since))
            // A deadline that passes between two refreshes is over at once.
            noFlyLine(noFly.flatMap { $0.until > now ? $0 : nil }, now: now)
        case .noFlyOnly(let noFly):
            // No surfacing to count an interval from, and a wait all the
            // same: it is what the screen then shows.
            if noFly.until > now {
                noFlyLine(noFly, now: now)
            } else {
                Label(L.okToFly, systemImage: "airplane")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.green)
            }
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

    private func clock(_ seconds: TimeInterval) -> some View {
        Text(ElapsedClock.text(seconds))
            .font(.system(size: 40, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            // The clock is what the screen is for: the lines around it give
            // way first when a small watch runs out of room.
            .layoutPriority(2)
    }

    @ViewBuilder
    private func noFlyLine(_ line: NoFlyLine?, now: Date) -> some View {
        if let line {
            // Never colour alone: the icon and the words carry it too.
            HStack(spacing: 4) {
                Image(systemName: "airplane")
                Text(L.noFly)
                Text(ElapsedClock.text(line.until.timeIntervalSince(now)))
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
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        } else {
            Label(L.okToFly, systemImage: "airplane")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.green)
        }
    }
}
