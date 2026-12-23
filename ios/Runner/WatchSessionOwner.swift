import Foundation
import WatchConnectivity

enum WatchLinkError: LocalizedError {
  case sessionNotActive

  var errorDescription: String? { "The watch session is not active." }
}

/// The phone's end of the session with the watch app (issue #637).
///
/// A WatchConnectivity session is one per process with one delegate, and
/// the system can wake the app in the background to deliver from the watch
/// before any scene or Flutter engine exists. So this object is created
/// once at launch and outlives every engine; `WatchLinkHandler`, which a
/// reconnecting scene recreates, only talks to it.
final class WatchSessionOwner: NSObject, WCSessionDelegate {
  static let shared = WatchSessionOwner()

  let inbox: WatchInboxStore

  /// Called on the main queue when the paired watch or its app changes.
  var onStatus: (() -> Void)?

  /// Called on the main queue when a mark or a request arrives.
  var onInbox: (() -> Void)?

  /// A state pushed before the session finished activating. Main queue only.
  private var waitingState: String?

  init(inbox: WatchInboxStore = .standard()) {
    self.inbox = inbox
  }

  private var session: WCSession? {
    WCSession.isSupported() ? WCSession.default : nil
  }

  private var active: WCSession? {
    guard let session, session.activationState == .activated else { return nil }
    return session
  }

  /// Starts the session. Does nothing on a device that cannot pair a watch.
  func activate() {
    guard let session else { return }
    session.delegate = self
    session.activate()
  }

  func status() -> [String: Bool] {
    guard let session else {
      return ["supported": false, "paired": false, "appInstalled": false]
    }
    let ready = session.activationState == .activated
    return [
      "supported": true,
      "paired": ready && session.isPaired,
      "appInstalled": ready && session.isWatchAppInstalled,
    ]
  }

  /// Replaces what the watch knows. The system keeps only the latest, so a
  /// state sent while the watch is out of reach is not queued behind older
  /// ones.
  func pushState(json: String) throws {
    guard let active else {
      waitingState = json
      return
    }
    try active.updateApplicationContext(["state": json])
  }

  /// Queues the site list for the watch as a file, replacing any list still
  /// on its way. Throws when the session cannot take it, so the caller does
  /// not count the list as sent.
  func sendSites(json: String, hash: String) throws {
    guard let active else { throw WatchLinkError.sessionNotActive }
    for transfer in active.outstandingFileTransfers
    where transfer.file.metadata?["kind"] as? String == "sites" {
      transfer.cancel()
      // A cancelled transfer is not sure to reach didFinish.
      try? FileManager.default.removeItem(at: transfer.file.fileURL)
    }
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("watch-sites-\(UUID().uuidString).json")
    try Data(json.utf8).write(to: url, options: .atomic)
    active.transferFile(url, metadata: ["kind": "sites", "hash": hash])
  }

  // MARK: WCSessionDelegate

  func session(
    _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {
    // On the main queue, where pushState sets the waiting state.
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      if activationState == .activated, let json = self.waitingState {
        self.waitingState = nil
        try? session.updateApplicationContext(["state": json])
      }
      self.onStatus?()
    }
  }

  // A second watch taking over: the session must be started again for it.
  func sessionDidBecomeInactive(_ session: WCSession) {}

  func sessionDidDeactivate(_ session: WCSession) {
    session.activate()
  }

  func sessionWatchStateDidChange(_ session: WCSession) {
    notify { $0.onStatus }
  }

  func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    switch userInfo["kind"] as? String {
    case "mark":
      guard let id = userInfo["id"] as? String, let json = userInfo["json"] as? String else {
        return
      }
      inbox.append(markJSON: json, id: id)
    case "needSites":
      inbox.sitesRequested = true
    default:
      return
    }
    notify { $0.onInbox }
  }

  func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
    try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
  }

  private func notify(_ callback: @escaping (WatchSessionOwner) -> (() -> Void)?) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      callback(self)?()
    }
  }
}
