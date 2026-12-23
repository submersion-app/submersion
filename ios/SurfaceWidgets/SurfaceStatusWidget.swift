import SwiftUI
import WidgetKit

/// Surface interval and no-fly time on the Home Screen and Lock Screen.
struct SurfaceStatusWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: SurfacePayload.widgetKind, provider: SurfaceTimeline()) { entry in
      SurfaceWidgetView(entry: entry)
        .surfaceStatusContext(entry.payload)
        .widgetBackground()
    }
    .configurationDisplayName("surface_status_widget_name")
    .description("surface_status_widget_description")
    .supportedFamilies([
      .systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline,
    ])
  }
}

struct SurfaceEntry: TimelineEntry {
  let date: Date
  let payload: SurfacePayload?
}

struct SurfaceTimeline: TimelineProvider {
  func placeholder(in context: Context) -> SurfaceEntry {
    SurfaceEntry(date: .now, payload: .load())
  }

  func getSnapshot(in context: Context, completion: @escaping (SurfaceEntry) -> Void) {
    completion(SurfaceEntry(date: .now, payload: .load()))
  }

  /// One entry per phase: the timers tick in between, and the app reloads
  /// the timeline when the dives change.
  func getTimeline(in context: Context, completion: @escaping (Timeline<SurfaceEntry>) -> Void) {
    let payload = SurfacePayload.load()
    let now = Date.now
    let entries = (payload?.timelineDates(from: now) ?? [now])
      .map { SurfaceEntry(date: $0, payload: payload) }
    let retry = payload == nil && SurfacePayload.isUnreadable
    completion(
      Timeline(entries: entries, policy: retry ? .after(now + 15 * 60) : .never))
  }
}

struct SurfaceWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: SurfaceEntry

  private var phase: SurfacePhase { entry.payload?.phase(at: entry.date) ?? .none }

  /// A widget cannot grow with the text, so past these sizes the numbers
  /// would be cut off.
  private var largestText: DynamicTypeSize {
    switch family {
    case .systemSmall, .systemMedium: .xLarge
    default: .large
    }
  }

  var body: some View {
    Group {
      if let payload = entry.payload, SurfaceNumber.single(for: phase) != nil {
        numbers(payload)
      } else {
        message
      }
    }
    .dynamicTypeSize(...largestText)
  }

  @ViewBuilder
  private func numbers(_ payload: SurfacePayload) -> some View {
    switch family {
    case .systemMedium:
      BothNumbers(payload: payload, date: entry.date)
    case .accessoryRectangular:
      RectangularNumbers(payload: payload, date: entry.date, phase: phase)
    case .accessoryCircular:
      CircularNumber(payload: payload, date: entry.date, phase: phase)
    case .accessoryInline:
      InlineNumber(payload: payload, date: entry.date, phase: phase)
    default:
      VStack(alignment: .leading, spacing: 8) {
        NumberColumn(
          number: .surfaceInterval, payload: payload, date: entry.date, showsClock: false)
        if phase == .noFly {
          NumberColumn(number: .noFly, payload: payload, date: entry.date, showsClock: false)
        } else {
          PhaseMessage(payload: payload, phase: phase).font(.caption)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
  }

  @ViewBuilder
  private var message: some View {
    let message = PhaseMessage(
      payload: entry.payload, phase: phase, iconAbove: family == .systemSmall)
    switch family {
    case .accessoryInline:
      message
    case .accessoryCircular:
      ZStack {
        AccessoryWidgetBackground()
        Image(systemName: message.icon).font(.title2)
      }
      .accessibilityElement()
      .accessibilityLabel(message.text)
    default:
      message
        .font(family == .accessoryRectangular ? .caption : .subheadline.weight(.medium))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
  }
}

/// Two rows: "SI 2:14" and "No-fly 21:45".
private struct RectangularNumbers: View {
  let payload: SurfacePayload
  let date: Date
  let phase: SurfacePhase

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      row(.surfaceInterval)
      if phase == .noFly {
        row(.noFly)
      } else {
        PhaseMessage(payload: payload, phase: phase).font(.caption)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder
  private func row(_ number: SurfaceNumber) -> some View {
    if let range = number.range(payload, at: date) {
      HStack(spacing: 0) {
        ShortestLabel(number: number, payload: payload)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(number.label(payload))
        Spacer(minLength: 4)
        // A timer in a widget asks for all the width there is, so it is held
        // to the width of its digits and the label keeps the rest.
        Text(verbatim: "00:00:00")
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.5)
          .hidden()
          .accessibilityHidden(true)
          .overlay(alignment: .trailing) {
            TickingTime(number: number, range: range).multilineTextAlignment(.trailing)
          }
          .layoutPriority(1)
          .widgetAccentable()
      }
      .font(.headline)
      .accessibilityElement(children: .combine)
    }
  }
}

private struct CircularNumber: View {
  let payload: SurfacePayload
  let date: Date
  let phase: SurfacePhase

  var body: some View {
    if let number = SurfaceNumber.single(for: phase),
      let range = number.range(payload, at: date)
    {
      ZStack {
        AccessoryWidgetBackground()
        VStack(spacing: 0) {
          Image(systemName: number.icon)
            .font(.caption)
            .accessibilityLabel(number.label(payload))
          TickingTime(number: number, range: range)
            .font(.system(.body, design: .rounded).weight(.semibold))
            .multilineTextAlignment(.center)
        }
        .padding(4)
      }
      .accessibilityElement(children: .combine)
    }
  }
}

private struct InlineNumber: View {
  let payload: SurfacePayload
  let date: Date
  let phase: SurfacePhase

  var body: some View {
    if let number = SurfaceNumber.single(for: phase),
      let range = number.range(payload, at: date)
    {
      Label {
        TickingTime(number: number, range: range)
      } icon: {
        Image(systemName: number.icon).accessibilityLabel(number.label(payload))
      }
    }
  }
}

extension View {
  /// Required from iOS 17; before it, the widget pads itself.
  @ViewBuilder
  fileprivate func widgetBackground() -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(.background, for: .widget)
    } else {
      modifier(LegacyPadding())
    }
  }
}

private struct LegacyPadding: ViewModifier {
  @Environment(\.widgetFamily) private var family

  func body(content: Content) -> some View {
    content.padding(family == .systemSmall || family == .systemMedium ? 16 : 0)
  }
}
