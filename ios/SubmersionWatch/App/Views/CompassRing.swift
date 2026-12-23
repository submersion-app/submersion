import SwiftUI

/// A compass card under a fixed lubber line: north turns with the watch,
/// and the set bearing rides the card as a marker to bring to the top.
struct CompassRing: View {
    /// Degrees from magnetic north, or nil when there is no heading.
    let heading: Double?
    let bearing: Double?
    let trusted: Bool

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle()
                    .stroke(.secondary.opacity(0.5), lineWidth: 2)
                // The card: turned against the heading.
                ZStack {
                    ForEach(0..<12, id: \.self) { tick in
                        Capsule()
                            .fill(tick == 0 ? Color.red : Color.secondary)
                            .frame(width: tick == 0 ? 4 : 2, height: tick % 3 == 0 ? 10 : 6)
                            .offset(y: -size / 2 + 8)
                            .rotationEffect(.degrees(Double(tick) * 30))
                    }
                    if let bearing {
                        Image(systemName: "arrowtriangle.down.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.teal)
                            .offset(y: -size / 2 - 2)
                            .rotationEffect(.degrees(bearing))
                    }
                }
                .rotationEffect(.degrees(-(heading ?? 0)))
                // The lubber line: where the top of the watch points.
                Capsule()
                    .fill(.primary)
                    .frame(width: 3, height: 14)
                    .offset(y: -size / 2 + 10)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(heading != nil && trusted ? 1 : 0.35)
        }
    }
}
