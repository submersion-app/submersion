import Flutter
import UIKit
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var systemBarLayoutView: SystemBarLayoutView?
  private var bookmarkHandler: SecurityScopedBookmarkHandler?
  private var icloudHandler: ICloudContainerHandler?
  private var metadataHandler: MetadataWriteHandler?
  private var photoMetadataHandler: PhotoMetadataHandler?
  private var localMediaHandler: LocalMediaHandler?
  private var backupBookmarkHandler: BackupBookmarkHandler?
  private var deviceNameHandler: DeviceNameHandler?
  private var systemProxyHandler: SystemProxyHandler?
  private var multipeerHandler: MultipeerHandler?
  private var healthExportHandler: HealthExportHandler?
  private var deviceStorageHandler: DeviceStorageHandler?
  private var watchLinkHandler: WatchLinkHandler?
  private var surfaceStatusHandler: SurfaceStatusHandler?

  // The app uses the UIScene lifecycle (UIApplicationSceneManifest in
  // Info.plist): iOS 27 refuses to launch an app built with its SDK that does
  // not. The Flutter engine is created when the scene connects, after this
  // method returns, so only app-level work belongs here. Plugins and method
  // channels register in didInitializeImplicitFlutterEngine below.
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    clearStaleLaunchScreenCache()
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
      AppDelegate.registerBackgroundHandlers(with: registry)
    }
    // BGTaskScheduler only delivers a task to a relaunched app whose launch
    // handler was registered before launch finished. With scenes the plugin
    // registers too late to do this itself. Submitting a permitted name that
    // has no handler throws, so every name background_service.dart schedules
    // is registered here, a first launch included, and listed under
    // BGTaskSchedulerPermittedIdentifiers in Info.plist.
    WorkmanagerPlugin.registerBGProcessingTask(withIdentifier: "com.submersion.backup")
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "com.submersion.notificationRefresh",
      earliestBeginInSeconds: NSNumber(value: 6 * 60 * 60)
    )
    // After the lines above, which set the refresh interval: a name that
    // already has a handler is left alone.
    WorkmanagerPlugin.registerLaunchHandlers()

    // The watch can deliver while the app runs in the background, before a
    // scene or an engine exists, so the session starts with the process
    // (issue #637). Its channel registers with the other handlers below.
    WatchSessionOwner.shared.activate()

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Registers the channel handlers a background task needs on the engine it
  /// runs on, which GeneratedPluginRegistrant does not know about. Through them
  /// a scheduled backup reaches a custom database folder, the backup folder
  /// and iCloud (issue #6088).
  ///
  /// Each handler is published, so the engine keeps it and it goes, with any
  /// security-scoped access it holds, when the engine does.
  private static func registerBackgroundHandlers(with registry: FlutterPluginRegistry) {
    if let registrar = registry.registrar(forPlugin: "SecurityScopedBookmarkHandler") {
      registrar.publish(SecurityScopedBookmarkHandler(registrar: registrar))
    }
    if let registrar = registry.registrar(forPlugin: "BackupBookmarkHandler") {
      registrar.publish(BackupBookmarkHandler(registrar: registrar))
    }
    if let registrar = registry.registrar(forPlugin: "ICloudContainerHandler") {
      registrar.publish(ICloudContainerHandler(messenger: registrar.messenger()))
    }
  }

  // Called when the storyboard's FlutterViewController creates its engine as
  // the scene connects: once per launch, and again with a fresh engine if iOS
  // disconnects the scene and later reconnects it.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // Handlers left from an earlier engine still hold security-scoped access.
    releaseSecurityScopedAccess()

    let registry = engineBridge.pluginRegistry
    GeneratedPluginRegistrant.register(with: registry)

    if let registrar = registry.registrar(forPlugin: "SystemBarLayout") {
      systemBarLayoutView?.removeFromSuperview()
      let observer = SystemBarLayoutView(frame: .zero)
      observer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      observer.isUserInteractionEnabled = false
      FlutterEventChannel(name: "app.submersion/system_bar_layout",
                          binaryMessenger: registrar.messenger()).setStreamHandler(observer)
      systemBarLayoutView = observer
      // The implicit engine initializes before the storyboard finishes loading.
      DispatchQueue.main.async { [weak observer] in
        guard let observer, let rootView = registrar.viewController?.view else { return }
        observer.frame = rootView.bounds
        rootView.addSubview(observer)
      }
    }

    if let bookmarkRegistrar = registry.registrar(forPlugin: "SecurityScopedBookmarkHandler") {
      bookmarkHandler = SecurityScopedBookmarkHandler(registrar: bookmarkRegistrar)
    }
    if let icloudRegistrar = registry.registrar(forPlugin: "ICloudContainerHandler") {
      icloudHandler = ICloudContainerHandler(messenger: icloudRegistrar.messenger())
    }
    if let metadataRegistrar = registry.registrar(forPlugin: "MetadataWriteHandler") {
      metadataHandler = MetadataWriteHandler(messenger: metadataRegistrar.messenger())
    }
    if let photoMetadataRegistrar = registry.registrar(forPlugin: "PhotoMetadataHandler") {
      photoMetadataHandler = PhotoMetadataHandler(messenger: photoMetadataRegistrar.messenger())
    }
    if let localMediaRegistrar = registry.registrar(forPlugin: "LocalMediaHandler") {
      localMediaHandler = LocalMediaHandler(messenger: localMediaRegistrar.messenger())
    }
    if let backupRegistrar = registry.registrar(forPlugin: "BackupBookmarkHandler") {
      backupBookmarkHandler = BackupBookmarkHandler(registrar: backupRegistrar)
    }
    if let deviceNameRegistrar = registry.registrar(forPlugin: "DeviceNameHandler") {
      deviceNameHandler = DeviceNameHandler(messenger: deviceNameRegistrar.messenger())
    }
    if let systemProxyRegistrar = registry.registrar(forPlugin: "SystemProxyHandler") {
      systemProxyHandler = SystemProxyHandler(messenger: systemProxyRegistrar.messenger())
    }
    if let multipeerRegistrar = registry.registrar(forPlugin: "MultipeerHandler") {
      multipeerHandler = MultipeerHandler(messenger: multipeerRegistrar.messenger())
    }
    if let healthExportRegistrar = registry.registrar(forPlugin: "HealthExportHandler") {
      healthExportHandler = HealthExportHandler(messenger: healthExportRegistrar.messenger())
    }
    if let deviceStorageRegistrar = registry.registrar(forPlugin: "DeviceStorageHandler") {
      deviceStorageHandler = DeviceStorageHandler(messenger: deviceStorageRegistrar.messenger())
    }
    if let watchLinkRegistrar = registry.registrar(forPlugin: "WatchLinkHandler") {
      watchLinkHandler = WatchLinkHandler(messenger: watchLinkRegistrar.messenger())
    }
    if let surfaceStatusRegistrar = registry.registrar(forPlugin: "SurfaceStatusHandler") {
      surfaceStatusHandler = SurfaceStatusHandler(messenger: surfaceStatusRegistrar.messenger())
    }
  }

  override func applicationWillTerminate(_ application: UIApplication) {
    releaseSecurityScopedAccess()
  }

  /// Stops the security-scoped access the folder and media handlers hold.
  private func releaseSecurityScopedAccess() {
    bookmarkHandler?.cleanup()
    backupBookmarkHandler?.releaseAll()
    localMediaHandler?.releaseAll()
  }

  /// iOS caches launch screen snapshots in Library/SplashBoard.
  /// The cache can survive app updates, causing stale launch screens
  /// to flash briefly on startup. Clear it once per new app version.
  private func clearStaleLaunchScreenCache() {
    let defaults = UserDefaults.standard
    let key = "lastLaunchScreenVersion"
    let current = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""

    guard defaults.string(forKey: key) != current else { return }
    defaults.set(current, forKey: key)

    if let libraryDir = FileManager.default.urls(
      for: .libraryDirectory, in: .userDomainMask
    ).first {
      let splashBoard = libraryDir.appendingPathComponent("SplashBoard")
      try? FileManager.default.removeItem(at: splashBoard)
    }
  }
}

/// Observes the Flutter window, including folding, rotation and Split View.
private final class SystemBarLayoutView: UIView, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  /// The last value sent, with NSNull for "no bar layout" so that state is
  /// sent once rather than on every layout pass.
  private var previous: NSObject?

  override init(frame: CGRect) {
    super.init(frame: frame)
    if #available(iOS 27.1, *) {
      registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) {
        (view: SystemBarLayoutView, _: UITraitCollection) in
        view.publishLayout()
      }
    }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    publishLayout()
  }

  override func safeAreaInsetsDidChange() {
    super.safeAreaInsetsDidChange()
    publishLayout()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    publishLayout()
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    previous = nil
    publishLayout()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func publishLayout() {
    guard #available(iOS 27.1, *), traitCollection.userInterfaceIdiom == .phone else {
      send(NSNull())
      return
    }
    guard sink != nil, let window, let root = superview else { return }
    let edge = traitCollection.verticalBarEdge
    let left = systemBarIsOnTheLeft(
      leading: edge == .leading, direction: traitCollection.layoutDirection)
    let vertical = edge != .unspecified
    let insets = root.safeAreaInsets
    let statusFrame = window.windowScene.flatMap { scene -> CGRect? in
      guard let frame = scene.statusBarManager?.statusBarFrame, !frame.isEmpty else { return nil }
      // Split View can offset the scene from the screen origin.
      return root.convert(frame, from: scene.effectiveGeometry.coordinateSpace)
    }
    let width = systemBarColumnWidth(
      in: bounds, left: left, inset: left ? insets.left : insets.right,
      statusFrame: vertical ? statusFrame : nil
    )
    let column = CGRect(x: left ? 0 : bounds.width - width,
                        y: 0, width: width, height: bounds.height)
    let occlusions = root.reservedRegions(kind: .occlusion).filter(\.isActive).map(\.frame)
    let reserved = systemBarColumnInsets(
      height: bounds.height, top: insets.top,
      obstructions: ([statusFrame].compactMap { $0 } + occlusions)
        .filter { $0.intersects(column) })
    let value: NSDictionary = [
      "edge": vertical ? (left ? "left" : "right") : "horizontal",
      "top": reserved.top, "bottom": reserved.bottom, "width": width,
    ]
    send(value)
  }

  /// The standard codec delivers NSNull to Dart as null.
  private func send(_ value: NSObject) {
    guard let sink, previous != value else { return }
    previous = value
    sink(value)
  }
}

/// Which side of the screen the system bar is on. The hardware fixes that side,
/// but UIKit names it by the layout direction, so in Arabic and Hebrew the bar
/// on the right is the leading one.
func systemBarIsOnTheLeft(
  leading: Bool, direction: UITraitEnvironmentLayoutDirection
) -> Bool {
  leading != (direction == .rightToLeft)
}

/// A side status column can extend beyond the safe area. Ignore the empty
/// frame of a hidden status bar and stale frames from the opposite edge.
func systemBarColumnWidth(
  in bounds: CGRect, left: Bool, inset: CGFloat, statusFrame: CGRect?
) -> CGFloat {
  let minimum = max(44, inset)
  guard let frame = statusFrame, !frame.isEmpty, frame.intersects(bounds) else {
    return minimum
  }
  let extent = left ? frame.maxX - bounds.minX : bounds.maxX - frame.minX
  return extent < bounds.width / 2 ? max(minimum, extent) : minimum
}

/// What the status area and the camera take from each end of the bar column.
/// The camera is at the bottom of it when a folded Duo is turned one way.
func systemBarColumnInsets(
  height: CGFloat, top: CGFloat, obstructions: [CGRect]
) -> (top: CGFloat, bottom: CGFloat) {
  var start = top
  var end = height
  for frame in obstructions {
    if frame.midY < height / 2 {
      start = max(start, frame.maxY)
    } else {
      end = min(end, frame.minY)
    }
  }
  start = min(start, height)
  return (start, height - max(start, end))
}
