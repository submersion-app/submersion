import Cocoa
import FlutterMacOS
import Sparkle

extension SUAppcast {
    public func toDictionary() -> NSDictionary {
        let dict: NSDictionary = [
            "items": self.items.map({ item in
                return item.toDictionary()
            }),
        ]
        return dict;
    }
}

extension SUAppcastItem {
    
    
    public func toDictionary() -> NSDictionary {
        let dict: NSDictionary = [
            "versionString": self.versionString,
            "displayVersionString": self.displayVersionString,
            "fileURL": self.fileURL?.absoluteString ?? "",
            "contentLength": self.contentLength,
            "infoURL": self.infoURL?.absoluteString ?? "",
            "title":self.title ?? "",
            "dateString": self.dateString ?? "",
            "releaseNotesURL":self.releaseNotesURL?.absoluteString ?? "",
            "itemDescription":self.itemDescription ?? "",
            "itemDescriptionFormat": self.itemDescriptionFormat ?? "",
            "fullReleaseNotesURL": self.fullReleaseNotesURL ?? "",
            "minimumSystemVersion": self.minimumSystemVersion ?? "",
            "minimumOperatingSystemVersionIsOK": self.minimumOperatingSystemVersionIsOK,
            "maximumSystemVersion": self.maximumSystemVersion ?? "",
            "maximumOperatingSystemVersionIsOK": self.maximumOperatingSystemVersionIsOK,
            "channel": self.channel ?? "",
        ]
        return dict;
    }
}

public class AutoUpdater: NSObject, SPUUpdaterDelegate {
    var _userDriver: SPUStandardUserDriver?
    var _updater: SPUUpdater?
    var feedURL: URL?
    public var onEvent:((String, NSDictionary) -> Void)?
    private var _canCheckObservation: NSKeyValueObservation?
    private lazy var _userCheckGate = UserUpdateCheckGate(
        canCheck: { [weak self] in self?._updater?.canCheckForUpdates ?? false },
        check: { [weak self] in self?._updater?.checkForUpdates() }
    )

    override init() {
        super.init()
        let hostBundle: Bundle = Bundle.main

        _userDriver = SPUStandardUserDriver(hostBundle: hostBundle, delegate: nil)
        _updater = SPUUpdater(
            hostBundle: hostBundle,
            applicationBundle: hostBundle,
            userDriver: _userDriver!,
            delegate: self
        )
        // The gate is main-thread only, whichever thread Sparkle changes
        // the property on.
        _canCheckObservation = _updater?.observe(\.canCheckForUpdates) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if self._userCheckGate.isPending && self._updater?.canCheckForUpdates == true {
                    NSLog("[AutoUpdater] Sparkle can check again; retrying the held Check for Updates")
                }
                self._userCheckGate.canCheckForUpdatesDidChange()
            }
        }
        _updater?.clearFeedURLFromUserDefaults()
        try? _updater?.start()
    }
    
    public func feedURLString(for updater: SPUUpdater) -> String? {
        return feedURL?.absoluteString
    }

    public func setFeedURL(_ feedURL: URL?) {
        self.feedURL = feedURL
        try? _updater?.start()
    }
    
    /// User-initiated check. Waits out a background session instead of being
    /// dropped by Sparkle (issue #5346).
    public func checkForUpdates() {
        _userCheckGate.request()
        if _userCheckGate.isPending {
            NSLog("[AutoUpdater] Sparkle session in progress; holding Check for Updates until it ends")
        }
    }
    
    public func checkForUpdatesInBackground() {
        _updater?.checkForUpdatesInBackground()
    }
    
    public func setScheduledCheckInterval(_ interval: Int) {
        _updater?.updateCheckInterval = TimeInterval(interval)
    }
    
    // SPUUpdaterDelegate
    
    public func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        // Sparkle aborts with these when no update was found (already sent as
        // update-not-available) and when the user cancels the install's
        // authorization prompt. Neither is a failure to show the user.
        if AutoUpdater.isQuietAbort(error) { return }
        let data: NSDictionary = [
            "error": error.localizedDescription,
        ]
        _emitEvent("error", data);
    }
    
    public func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        let data: NSDictionary = [
            "appcast": appcast.toDictionary()
        ]
        _emitEvent("checking-for-update", data)
    }
    
    public func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let data: NSDictionary = [
            "appcastItem": item.toDictionary()
        ]
        _emitEvent("update-available", data)
    }
    
    public func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        let data: NSDictionary = [
            "error": error.localizedDescription,
        ]
        _emitEvent("update-not-available", data)
    }
    
    public func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) {
        let data: NSDictionary = [
            "appcastItem": item.toDictionary()
        ]
        _emitEvent("update-downloaded", data)
    }
    
    public func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        let data: NSDictionary = [
            "appcastItem": item.toDictionary()
        ]
        _emitEvent("before-quit-for-update", data)
        return true
    }
    
    /// Whether an abort is one of the two Sparkle documents as routine:
    /// `SUNoUpdateError` and `SUInstallationCanceledError`.
    public static func isQuietAbort(_ error: Error) -> Bool {
        let nsError = error as NSError
        guard nsError.domain == SUSparkleErrorDomain else { return false }
        return nsError.code == Int(SUError.noUpdateError.rawValue)
            || nsError.code == Int(SUError.installationCanceledError.rawValue)
    }

    public func _emitEvent(_ eventName: String, _ data: NSDictionary) {
        if (onEvent != nil) {
            onEvent!(eventName, data)
        }
    }
}
