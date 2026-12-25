import ActivityKit
import SwiftUI
import WidgetKit

/// The first hours after a dive, on the Lock Screen, in the Dynamic Island and
/// in the Apple Watch Smart Stack.
struct SurfaceLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: SurfaceActivityAttributes.self) { context in
      ActivityContentView(payload: context.state, date: context.shownDate)
        .surfaceStatusContext(context.state)
        // Past this, long labels break mid-word, and iOS cuts a Live
        // Activity off at 160 points of height.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    } dynamicIsland: { context in
      island(context.state, date: context.shownDate)
        .widgetURL(SurfacePayload.link)
    }
    .withWatchSize()
  }

  private func island(_ payload: SurfacePayload, date: Date) -> DynamicIsland {
    let single = SurfaceNumber.single(for: payload.phase(at: date)) ?? .surfaceInterval
    return DynamicIsland {
      DynamicIslandExpandedRegion(.bottom) {
        BothNumbers(payload: payload, date: date)
          .surfaceStatusContext(payload)
          .padding(.horizontal, 4)
          .dynamicTypeSize(...DynamicTypeSize.xxLarge)
      }
    } compactLeading: {
      IslandNumber(number: .surfaceInterval, payload: payload, date: date)
    } compactTrailing: {
      if single == .noFly {
        IslandNumber(number: .noFly, payload: payload, date: date)
      } else {
        Image(systemName: "checkmark.circle").accessibilityLabel(payload.labels.clear)
      }
    } minimal: {
      IslandNumber(number: single, payload: payload, date: date, stacked: true)
    }
  }
}

extension ActivityViewContext where Attributes == SurfaceActivityAttributes {
  /// iOS redraws a stale activity without the app: from then on the
  /// restriction is over, whatever the clock said when it was last drawn.
  fileprivate var shownDate: Date {
    isStale ? max(state.noFlyUntil ?? .now, .now) : .now
  }
}

private struct IslandNumber: View {
  let number: SurfaceNumber
  let payload: SurfacePayload
  let date: Date
  var stacked = false

  var body: some View {
    if let range = number.range(payload, at: date) {
      let layout =
        stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 3))
      layout {
        Image(systemName: number.icon)
          .font(stacked ? .system(size: 9) : .caption2)
          .accessibilityLabel(number.label(payload))
        TickingTime(number: number, range: range)
          .font(stacked ? .system(size: 11, weight: .semibold) : .caption.weight(.semibold))
          .multilineTextAlignment(.center)
          .frame(maxWidth: stacked ? 34 : 56)
      }
      .foregroundStyle(number.color)
      .environment(\.locale, Locale(identifier: payload.language))
      .accessibilityElement(children: .combine)
    }
  }
}

/// The Lock Screen, or the watch's own small layout from iOS 18.
private struct ActivityContentView: View {
  let payload: SurfacePayload
  let date: Date

  var body: some View {
    if #available(iOS 18.0, *) {
      FamilyContent(payload: payload, date: date)
    } else {
      BothNumbers(payload: payload, date: date).padding()
    }
  }
}

@available(iOS 18.0, *)
private struct FamilyContent: View {
  @Environment(\.activityFamily) private var family
  let payload: SurfacePayload
  let date: Date

  var body: some View {
    if family == .small {
      let phase = payload.phase(at: date)
      let layout =
        phase == .noFly
        ? AnyLayout(HStackLayout(spacing: 8))
        : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      layout {
        column(.surfaceInterval)
        if phase == .noFly {
          column(.noFly)
        } else {
          PhaseMessage(payload: payload, phase: phase)
            .font(.caption)
            .lineLimit(phase == .clear ? 1 : 3)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 8)
      .dynamicTypeSize(...DynamicTypeSize.large)
    } else {
      BothNumbers(payload: payload, date: date).padding()
    }
  }

  private func column(_ number: SurfaceNumber) -> some View {
    NumberColumn(
      number: number, payload: payload, date: date,
      timeFont: .title3.weight(.semibold), showsClock: false, narrow: true)
  }
}

extension WidgetConfiguration {
  fileprivate func withWatchSize() -> some WidgetConfiguration {
    if #available(iOS 18.0, *) {
      return supplementalActivityFamilies([.small])
    } else {
      return self
    }
  }
}
