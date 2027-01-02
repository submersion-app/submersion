import SwiftUI

@main
struct SubmersionWatchApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.location)
                .task {
                    #if DEBUG
                        let arguments = ProcessInfo.processInfo.arguments
                        if let flag = arguments.firstIndex(of: "-demoState"),
                            arguments.indices.contains(flag + 1)
                        {
                            model.seedForDemo(arguments[flag + 1])
                            return
                        }
                    #endif
                    model.start()
                }
        }
    }
}
