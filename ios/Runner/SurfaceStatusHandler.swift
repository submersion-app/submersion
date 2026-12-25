import ActivityKit
import Flutter
import UIKit
import WidgetKit

/// Shows the diver's surface interval and no-fly time outside the app: in the
/// widget and in a Live Activity (issue #5255).
///
/// Methods (channel: app.submersion/surface_status), called by
/// `MethodChannelSurfaceStatusBridge`:
///   - publish(payload) -> Bool     hands the widget its content
///   - support() -> String          "unsupported", "offInSettings" or "on"
///   - presence() -> String         "none", "active" or "ended"
///   - start(payload, staleAtMs) -> Bool
///   - update(payload, staleAtMs)
///   - end()
///
/// What to show and when is decided in Dart, where it is unit-tested.
final class SurfaceStatusHandler: NSObject {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "app.submersion/surface_status", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "publish":
      publish(call, result: result)
    case "support":
      result(Self.support)
    case "presence", "start", "update", "end":
      guard #available(iOS 16.2, *) else {
        result(call.method == "presence" ? "none" : nil)
        return
      }
      Task { @MainActor in await self.handleActivity(call, result: result) }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func publish(_ call: FlutterMethodCall, result: FlutterResult) {
    do {
      try payload(of: call).save()
      WidgetCenter.shared.reloadTimelines(ofKind: SurfacePayload.widgetKind)
      result(true)
    } catch {
      result(Self.flutterError(error))
    }
  }

  private static var support: String {
    guard #available(iOS 16.2, *), !ProcessInfo.processInfo.isiOSAppOnMac else {
      return "unsupported"
    }
    if UIDevice.current.userInterfaceIdiom == .pad {
      guard #available(iOS 17.0, *) else { return "unsupported" }
    }
    return ActivityAuthorizationInfo().areActivitiesEnabled ? "on" : "offInSettings"
  }

  @available(iOS 16.2, *)
  @MainActor
  private func handleActivity(_ call: FlutterMethodCall, result: FlutterResult) async {
    do {
      switch call.method {
      case "presence":
        result(presence)
      case "start":
        let content = try content(of: call)
        // One at a time, also after a crash or an activity iOS ended.
        await endAll()
        _ = try Activity.request(
          attributes: SurfaceActivityAttributes(), content: content, pushType: nil)
        result(true)
      case "update":
        let content = try content(of: call)
        for activity in Activity<SurfaceActivityAttributes>.activities {
          await activity.update(content)
        }
        result(nil)
      default:
        await endAll()
        result(nil)
      }
    } catch {
      result(Self.flutterError(error))
    }
  }

  @available(iOS 16.2, *)
  private var presence: String {
    let states = Activity<SurfaceActivityAttributes>.activities.map(\.activityState)
    if states.contains(where: { $0 == .active || $0 == .stale }) { return "active" }
    return states.contains(.ended) ? "ended" : "none"
  }

  @available(iOS 16.2, *)
  private func endAll() async {
    for activity in Activity<SurfaceActivityAttributes>.activities {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }

  @available(iOS 16.2, *)
  private func content(of call: FlutterMethodCall) throws -> ActivityContent<SurfacePayload> {
    let staleAt = (call.arguments as? [String: Any])?["staleAtMs"] as? NSNumber
    return ActivityContent(
      state: try payload(of: call),
      staleDate: staleAt.map { Date(timeIntervalSince1970: $0.doubleValue / 1000) })
  }

  private func payload(of call: FlutterMethodCall) throws -> SurfacePayload {
    try SurfacePayload(json: (call.arguments as? [String: Any])?["payload"] as? String ?? "")
  }

  private static func flutterError(_ error: Error) -> FlutterError {
    FlutterError(code: "surfaceStatus", message: String(describing: error), details: nil)
  }
}
