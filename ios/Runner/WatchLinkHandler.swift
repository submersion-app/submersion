import Flutter
import Foundation

/// The `app.submersion/watch_link` channel (issue #637): the Dart side's
/// way to the watch session that `WatchSessionOwner` keeps.
///
/// Dart calls `status`, `pushState`, `sendSites`, `pendingMarks`,
/// `ackMarks` and `takeSitesRequest`; this calls `onStatus` with the status
/// map and `onInbox` with nothing. A scene that reconnects makes a new
/// handler on a fresh engine, which takes over the owner's callbacks.
class WatchLinkHandler: NSObject {
  private let channel: FlutterMethodChannel
  private let owner: WatchSessionOwner

  init(messenger: FlutterBinaryMessenger, owner: WatchSessionOwner = .shared) {
    channel = FlutterMethodChannel(name: "app.submersion/watch_link", binaryMessenger: messenger)
    self.owner = owner
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    owner.onStatus = { [weak self] in
      guard let self else { return }
      self.channel.invokeMethod("onStatus", arguments: self.owner.status())
    }
    owner.onInbox = { [weak self] in
      self?.channel.invokeMethod("onInbox", arguments: nil)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "status":
      result(owner.status())
    case "pushState":
      guard let json = call.arguments as? String else {
        return result(badArguments(call.method))
      }
      attempt(result) { try self.owner.pushState(json: json) }
    case "sendSites":
      guard
        let arguments = call.arguments as? [String: Any],
        let json = arguments["json"] as? String,
        let hash = arguments["hash"] as? String
      else { return result(badArguments(call.method)) }
      attempt(result) { try self.owner.sendSites(json: json, hash: hash) }
    case "pendingMarks":
      result(owner.inbox.pending().map { ["id": $0.id, "json": $0.json] })
    case "ackMarks":
      guard let ids = call.arguments as? [String] else {
        return result(badArguments(call.method))
      }
      owner.inbox.remove(ids: ids)
      result(nil)
    case "takeSitesRequest":
      let asked = owner.inbox.sitesRequested
      owner.inbox.sitesRequested = false
      result(asked)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func attempt(_ result: FlutterResult, _ work: () throws -> Void) {
    do {
      try work()
      result(nil)
    } catch {
      result(
        FlutterError(code: "watchLinkFailed", message: error.localizedDescription, details: nil))
    }
  }

  private func badArguments(_ method: String) -> FlutterError {
    FlutterError(code: "badArguments", message: "Bad arguments for \(method)", details: nil)
  }
}
