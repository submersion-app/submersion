import SwiftUI

/// The watch's few settings: whose values it shows, the experimental
/// underwater mode, and what it has recorded.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var stored = MotionRecorder.stored()

    var body: some View {
        List {
            if let name = model.phoneState?.diverName, model.isLinked, !name.isEmpty {
                Text(L.forDiver(name))
                    .font(.footnote)
            }
            Section {
                Toggle(
                    isOn: Binding(
                        get: { model.underwaterMode }, set: { model.underwaterMode = $0 })
                ) {
                    VStack(alignment: .leading) {
                        Text(L.underwaterMode)
                        Text(L.experimental)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text(L.underwaterModeBody)
            }
            Section {
                HStack {
                    Text(L.recordings)
                    Spacer()
                    Text("\(stored.count)")
                        .foregroundStyle(.secondary)
                    Text(ByteCountFormatter.string(
                        fromByteCount: Int64(stored.bytes), countStyle: .file))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text(L.guideline)
            }
        }
        .navigationTitle(L.settings)
        .onAppear { stored = MotionRecorder.stored() }
    }
}
