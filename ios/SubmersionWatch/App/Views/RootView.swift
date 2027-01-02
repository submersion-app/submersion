import SwiftUI

/// The app's screens: the pages a diver swipes between on the surface, and
/// the one screen shown during a dive in underwater mode.
struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("navigationAidNoticeShown") private var noticeShown = false

    var body: some View {
        Group {
            if model.openDive != nil && model.sessionRunning {
                UnderwaterView()
            } else {
                TabView {
                    SurfaceView()
                    CompassView()
                    TargetsView()
                    SettingsView()
                }
                .tabViewStyle(.verticalPage)
            }
        }
        // The teal of the compass's own marks: with no accent colour the
        // main button is grey and does not read as the thing to tap.
        .tint(.teal)
        // Closing the notice with the system's own button reads it too: a
        // binding that could not be set left that button dead.
        .sheet(
            isPresented: Binding(get: { !noticeShown }, set: { if !$0 { noticeShown = true } })
        ) {
            NoticeView(title: L.navigationAidTitle, message: L.navigationAidBody) {
                noticeShown = true
            }
        }
        .sheet(isPresented: $model.showShallowWaterNotice) {
            NoticeView(title: L.shallowWaterTitle, message: L.shallowWaterBody) {
                model.showShallowWaterNotice = false
            }
        }
        .sheet(
            isPresented: Binding(
                get: { model.lastSummary != nil }, set: { if !$0 { model.lastSummary = nil } })
        ) {
            if let summary = model.lastSummary {
                RecordingSummaryView(summary: summary) { model.lastSummary = nil }
            }
        }
    }
}
