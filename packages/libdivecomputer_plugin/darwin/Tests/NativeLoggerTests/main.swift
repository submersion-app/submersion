import Foundation

// Standalone test runner for NativeLogger (no XCTest: the LibDCDarwin package
// cannot build under SwiftPM because it depends on Flutter modules only
// present in the CocoaPods build). Run via run_native_tests.sh.

var failures = 0

func expect(_ condition: Bool, _ message: String, line: Int = #line) {
    if condition {
        print("PASS: \(message)")
    } else {
        print("FAIL: \(message) (main.swift:\(line))")
        failures += 1
    }
}

/// Stands in for the generated Pigeon class, one of which exists per engine.
final class DiveComputerFlutterApi {
    private(set) var lines: [String] = []

    func onLogEvent(category: String, level: String, message: String,
                    completion: @escaping (Result<Void, Error>) -> Void) {
        lines.append(message)
        completion(.success(()))
    }
}

/// Logs `text`, then runs the main queue until every line sent so far has
/// been handed over. `probe` is attached last, so once it has the line the
/// engines attached before it have been served as well.
func logAndWait(_ text: String) {
    let probe = DiveComputerFlutterApi()
    NativeLogger.attach(probe)
    NativeLogger.i("Test", category: "TST", text)
    let deadline = Date().addingTimeInterval(10)
    while probe.lines.isEmpty && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    expect(probe.lines == [text], "the line reached the last engine attached")
    NativeLogger.detach(probe)
}

// 1. A background engine that comes and goes leaves the app's own log link
// alone. With one shared link, the background engine's registration replaced
// it, and the app logged to a destroyed engine from then on (issue #6088).
do {
    let app = DiveComputerFlutterApi()
    NativeLogger.attach(app)
    logAndWait("before")

    let background = DiveComputerFlutterApi()
    NativeLogger.attach(background)
    logAndWait("during")
    NativeLogger.detach(background)
    logAndWait("after")

    expect(app.lines == ["before", "during", "after"],
           "the app's engine gets every line, whatever a background engine does")
    expect(background.lines == ["during"],
           "a detached engine gets nothing more")
    NativeLogger.detach(app)
}

// 2. iOS can replace the app's engine: the new one attaches before the old
// one is gone.
do {
    let old = DiveComputerFlutterApi()
    let new = DiveComputerFlutterApi()
    NativeLogger.attach(old)
    NativeLogger.attach(new)
    NativeLogger.detach(old)
    logAndWait("reconnected")

    expect(new.lines == ["reconnected"], "the new engine is the one that logs")
    expect(old.lines.isEmpty, "the replaced engine gets nothing")
    NativeLogger.detach(new)
}

print(failures == 0 ? "All NativeLogger tests passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
