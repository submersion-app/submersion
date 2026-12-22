import FlutterMacOS
import Foundation

/// Free space on a volume, and keeping a directory out of device backups, for
/// the offline copies keeper (issue #5443).
///
/// Methods (channel: app.submersion/device_storage):
///   - space({path}) -> {free: Int, total: Int}
///       free counts what the system would free for important use (purgeable
///       space included), which is what an app download competes for.
///   - excludeFromBackup({path}) -> nil
///       sets isExcludedFromBackup on the directory, so kept copies, which
///       can be downloaded again, stay out of iCloud and Time Machine.
class DeviceStorageHandler: NSObject {
    private let channel: FlutterMethodChannel

    init(messenger: FlutterBinaryMessenger) {
        channel = FlutterMethodChannel(
            name: "app.submersion/device_storage",
            binaryMessenger: messenger
        )
        super.init()
        channel.setMethodCallHandler(handle)
    }

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String else {
            result(FlutterError(code: "args", message: "path is required", details: nil))
            return
        }
        switch call.method {
        case "space":
            space(path: path, result: result)
        case "excludeFromBackup":
            excludeFromBackup(path: path, result: result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func space(path: String, result: @escaping FlutterResult) {
        let url = URL(fileURLWithPath: path)
        do {
            let values = try url.resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey,
                .volumeTotalCapacityKey,
            ])
            guard let total = values.volumeTotalCapacity else {
                result(FlutterError(code: "io", message: "no total capacity", details: nil))
                return
            }
            // A negative important-usage value is the system saying the
            // volume is already below safe capacity: keep it, so the keeper
            // holds, and fall back only when the value is unavailable.
            let free = values.volumeAvailableCapacityForImportantUsage.map { Int($0) }
                ?? (values.volumeAvailableCapacity ?? 0)
            result(["free": free, "total": total])
        } catch {
            result(FlutterError(code: "io", message: error.localizedDescription, details: nil))
        }
    }

    private func excludeFromBackup(path: String, result: @escaping FlutterResult) {
        var url = URL(fileURLWithPath: path, isDirectory: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try url.setResourceValues(values)
            result(nil)
        } catch {
            result(FlutterError(code: "io", message: error.localizedDescription, details: nil))
        }
    }
}
