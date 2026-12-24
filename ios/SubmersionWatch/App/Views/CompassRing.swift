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
                        // Sized from the ring, so they leave the same
                        // share of it clear on every watch.
                        Capsule()
                            .fill(tick == 0 ? Color.red : Color.secondary)
                            .frame(
                                width: tick == 0 ? 4 : 2,
                                height: size * (tick % 3 == 0 ? 0.08 : 0.05)
                            )
                            .offset(y: -size / 2 + size * 0.075)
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
                    .frame(width: 3, height: size * 0.11)
                    .offset(y: -size / 2 + size * 0.075)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(heading != nil && trusted ? 1 : 0.35)
        }
    }
}
