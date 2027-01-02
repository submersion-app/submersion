import SwiftUI

/// A short notice the diver acknowledges once.
struct NoticeView: View {
    let title: String
    let message: String
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.headline)
                Text(message)
                    .font(.footnote)
                Button(L.ok, action: onDone)
                    .buttonStyle(ActionButtonStyle())
            }
            .padding(.horizontal, 8)
        }
    }
}
