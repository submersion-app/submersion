import Foundation
import WatchConnectivity

/// The watch's end of the session with the phone app.
///
/// The phone sends its state as the application context (the system keeps
/// only the latest) and the site list as a file. The watch sends each dive
/// mark as a queued transfer, which the system delivers in order and keeps
/// across launches; a mark leaves the watch's own queue only when the
/// system reports that transfer finished.
final class PhoneLink: NSObject, WCSessionDelegate {
    /// Called on the main queue with the phone's newest state JSON.
    var onState: ((String) -> Void)?

    /// Called on the main queue with a newly received site list.
    var onSites: ((Data) -> Void)?

    /// Called on the main queue when the phone has the mark with this id.
    var onMarkDelivered: ((String) -> Void)?

    /// Which site list was asked for and when, so the request is made
    /// once, and again only if no list came.
    private var sitesRequests = SitesRequestGate()

    private var session: WCSession? {
        WCSession.isSupported() ? WCSession.default : nil
    }

    func activate() {
        guard let session else { return }
        session.delegate = self
        session.activate()
    }

    /// Queues [marks] for the phone, skipping any already on their way.
    func send(_ marks: [Mark]) {
        guard let session, session.activationState == .activated else { return }
        let queued = Set(
            session.outstandingUserInfoTransfers.compactMap { $0.userInfo["id"] as? String })
        for mark in marks where !queued.contains(mark.id) {
            session.transferUserInfo(["kind": "mark", "id": mark.id, "json": mark.wireJSON()])
        }
    }

    /// Asks the phone for the site list with [hash]: once, and again after
    /// a while when it is asked for and has still not come. Call on the
    /// main queue.
    func requestSites(hash: String) {
        guard let session, session.activationState == .activated,
            sitesRequests.shouldAsk(for: hash, now: Date())
        else { return }
        session.transferUserInfo(["kind": "needSites"])
    }

    /// Lets the next [requestSites] go out whatever was asked for before:
    /// the watch dropped its list when the link was switched off.
    func forgetSitesRequest() {
        sitesRequests.forget()
    }

    // MARK: WCSessionDelegate

    func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        deliver(context: session.receivedApplicationContext)
    }

    func session(
        _ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        deliver(context: applicationContext)
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard file.metadata?["kind"] as? String == "sites",
            let data = try? Data(contentsOf: file.fileURL)
        else { return }
        DispatchQueue.main.async { [weak self] in self?.onSites?(data) }
    }

    func session(
        _ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?
    ) {
        guard error == nil, userInfoTransfer.userInfo["kind"] as? String == "mark",
            let id = userInfoTransfer.userInfo["id"] as? String
        else { return }
        DispatchQueue.main.async { [weak self] in self?.onMarkDelivered?(id) }
    }

    private func deliver(context: [String: Any]) {
        guard let json = context["state"] as? String else { return }
        DispatchQueue.main.async { [weak self] in self?.onState?(json) }
    }
}
