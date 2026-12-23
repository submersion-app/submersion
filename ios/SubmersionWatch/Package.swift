// swift-tools-version:5.9
import PackageDescription

// Builds the watch app's logic (Core) on its own so `swift test` can run it
// on a Mac and in CI with no watch or simulator. The Xcode project does not
// reference this package: the watch target compiles the same Core files
// directly, beside the SwiftUI code in App.
let package = Package(
    name: "SubmersionWatchCore",
    platforms: [.macOS(.v13), .watchOS(.v10)],
    products: [
        .library(name: "SubmersionWatchCore", targets: ["SubmersionWatchCore"])
    ],
    targets: [
        .target(name: "SubmersionWatchCore", path: "Core"),
        .testTarget(
            name: "SubmersionWatchCoreTests",
            dependencies: ["SubmersionWatchCore"],
            path: "CoreTests"
        ),
    ]
)
