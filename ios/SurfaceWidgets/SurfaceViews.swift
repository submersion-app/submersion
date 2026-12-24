import SwiftUI
import WidgetKit

/// One of the two numbers: its colour, icon and timer. The icon and label go
/// with the colour everywhere, so colour is never the only cue.
enum SurfaceNumber {
  case surfaceInterval
  case noFly

  var icon: String {
    self == .noFly ? "airplane" : "clock.arrow.circlepath"
  }

  /// Darker on a light background, where the dark-mode tones would fall under
  /// 4.5:1.
  var color: Color {
    let (dark, light) =
      self == .noFly
      ? (UIColor(hex: 0xEFB04A), UIColor(hex: 0x8A5700))
      : (UIColor(hex: 0x3CC7E6), UIColor(hex: 0x006F8A))
    return Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
  }

  func label(_ payload: SurfacePayload) -> String {
    self == .noFly ? payload.labels.noFly : payload.labels.surfaceInterval
  }

  func shortLabel(_ payload: SurfacePayload) -> String {
    self == .noFly ? payload.labels.noFly : payload.labels.surfaceIntervalShort
  }

  func range(_ payload: SurfacePayload, at date: Date) -> ClosedRange<Date>? {
    self == .noFly ? payload.countdownRange(at: date) : payload.surfaceRange
  }

  func clockLine(_ payload: SurfacePayload) -> String? {
    self == .noFly ? payload.until() : payload.since()
  }

  /// The one to show where only one fits.
  static func single(for phase: SurfacePhase) -> SurfaceNumber? {
    switch phase {
    case .noFly: .noFly
    case .clear: .surfaceInterval
    case .inWater, .didYouSurface, .none: nil
    }
  }
}

extension UIColor {
  fileprivate convenience init(hex: UInt32) {
    self.init(
      red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
  }
}

/// A timer iOS ticks on its own, without the app or the extension running.
/// It keeps the seconds: without them iOS spells the time out in words, too
/// long for most of these places.
struct TickingTime: View {
  let number: SurfaceNumber
  let range: ClosedRange<Date>

  var body: some View {
    Text(timerInterval: range, countsDown: number == .noFly, showsHours: true)
      .monospacedDigit()
      .lineLimit(1)
      .minimumScaleFactor(0.5)
  }
}

/// A label over its number, with the clock time it counts from or to.
struct NumberColumn: View {
  let number: SurfaceNumber
  let payload: SurfacePayload
  let date: Date
  var timeFont: Font = .title.weight(.semibold)
  var showsClock = true
  var narrow = false

  var body: some View {
    if let range = number.range(payload, at: date) {
      VStack(alignment: .leading, spacing: 1) {
        title
          .font(.caption)
          .foregroundStyle(.secondary)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(number.label(payload))
        TickingTime(number: number, range: range)
          .font(timeFont)
          .foregroundStyle(number.color)
          .widgetAccentable()
        if showsClock, let clock = number.clockLine(payload) {
          Text(clock)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
    }
  }

  @ViewBuilder
  private var title: some View {
    if narrow {
      ShortestLabel(number: number, payload: payload, showsFull: true)
    } else {
      Label(number.label(payload), systemImage: number.icon)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
  }
}

/// The longest wording that fits whole: the full label where asked for, the
/// short one, or the icon on its own. A label cut off mid-word says less than its icon.
struct ShortestLabel: View {
  let number: SurfaceNumber
  let payload: SurfacePayload
  var showsFull = false

  var body: some View {
    ViewThatFits(in: .horizontal) {
      if showsFull { row(number.label(payload)) }
      row(number.shortLabel(payload))
      HStack(spacing: 4) {
        Image(systemName: number.icon)
        Text(number.shortLabel(payload)).font(.caption.weight(.semibold)).lineLimit(1)
      }
      Image(systemName: number.icon)
    }
  }

  private func row(_ label: String) -> some View {
    HStack(spacing: 4) {
      Image(systemName: number.icon)
      Text(label).lineLimit(1)
    }
  }
}

/// The phases that have a sentence instead of numbers.
struct PhaseMessage: View {
  let payload: SurfacePayload?
  let phase: SurfacePhase
  var iconAbove = false

  var body: some View {
    if iconAbove {
      VStack(alignment: .leading, spacing: 6) {
        Image(systemName: icon).font(.title3).accessibilityHidden(true)
        text.minimumScaleFactor(0.7)
      }
    } else {
      Label { text } icon: { Image(systemName: icon) }
        .minimumScaleFactor(0.7)
    }
  }

  var text: Text {
    guard let payload else { return Text("surface_status_open_to_start") }
    return switch phase {
    case .inWater: Text(payload.labels.inWater)
    case .didYouSurface: Text(payload.labels.didYouSurface)
    case .clear: Text(payload.labels.clear)
    case .noFly, .none: Text(payload.labels.noRecentDives)
    }
  }

  var icon: String {
    guard payload != nil else { return "arrow.up.forward.app" }
    return switch phase {
    case .inWater: "water.waves"
    case .didYouSurface: "questionmark.circle"
    case .clear: "checkmark.circle"
    case .noFly, .none: "moon.zzz"
    }
  }
}

/// Both numbers side by side, equal in size and weight, over the guideline in
/// force: the medium widget and the Live Activity on the Lock Screen.
struct BothNumbers: View {
  let payload: SurfacePayload
  let date: Date

  var body: some View {
    let phase = payload.phase(at: date)
    switch phase {
    case .noFly, .clear:
      VStack(alignment: .leading, spacing: 6) {
        HStack(alignment: .top, spacing: 12) {
          NumberColumn(number: .surfaceInterval, payload: payload, date: date)
          if phase == .noFly {
            NumberColumn(number: .noFly, payload: payload, date: date)
          } else {
            PhaseMessage(payload: payload, phase: phase)
              .font(.subheadline)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        if phase == .noFly, let guideline = payload.labels.guideline {
          Text(guideline)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
      }
    case .inWater, .didYouSurface, .none:
      PhaseMessage(payload: payload, phase: phase)
        .font(.headline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

extension View {
  /// The language and direction the app is set to, which need not be the
  /// phone's, and the page a tap opens.
  @ViewBuilder
  func surfaceStatusContext(_ payload: SurfacePayload?) -> some View {
    if let payload {
      environment(\.locale, Locale(identifier: payload.language))
        .environment(
          \.layoutDirection, payload.rightToLeft ? .rightToLeft : .leftToRight
        )
        .widgetURL(SurfacePayload.link)
    } else {
      self
    }
  }
}
