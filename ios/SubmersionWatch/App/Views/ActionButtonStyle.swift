import SwiftUI

/// The app's own button: a capsule 40 points tall. The system's standard
/// button takes 52 of the 160 or so points a page has, which squeezed the
/// clock and the heading the screens are for.
struct ActionButtonStyle: ButtonStyle {
    /// The one thing to tap on the screen; false for a lesser action.
    var prominent = true

    func makeBody(configuration: Configuration) -> some View {
        ActionButtonLabel(configuration: configuration, prominent: prominent)
    }
}

private struct ActionButtonLabel: View {
    @Environment(\.isEnabled) private var isEnabled
    let configuration: ButtonStyle.Configuration
    let prominent: Bool

    var body: some View {
        configuration.label
            .font(prominent ? .body.weight(.semibold) : .footnote.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
            .padding(.vertical, prominent ? 9 : 8)
            .padding(.horizontal, 10)
            // Black on teal for the main action: white on teal is too faint.
            .foregroundStyle(prominent ? Color.black : Color.teal)
            .background(
                Capsule().fill(prominent ? Color.teal : Color.white.opacity(0.14))
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
    }
}
