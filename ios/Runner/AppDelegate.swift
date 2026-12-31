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
        (registrar.viewController as? RunnerViewController)?.onStatusBarUpdate = {
          [weak observer] in observer?.setNeedsLayout()
        }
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
    if let surfaceStatusRegistrar = registry.registrar(forPlugin: "SurfaceStatusHandler") {
      surfaceStatusHandler = SurfaceStatusHandler(messenger: surfaceStatusRegistrar.messenger())
    }
  }

  override func application(
    _ application: UIApplication,
    supportedInterfaceOrientationsFor window: UIWindow?
  ) -> UIInterfaceOrientationMask {
    if let window, prefersPortraitOnCompactDisplay(window) {
      return .portrait
    }
    return super.application(application, supportedInterfaceOrientationsFor: window)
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

/// The storyboard's Flutter view controller. Flutter asks it to update the
/// status bar whenever a page hides or shows it. A view has no signal of its
/// own for that, and UIKit does not promise a layout pass, so the rail's
/// layout is told from here (#6252).
final class RunnerViewController: FlutterViewController {
  var onStatusBarUpdate: (() -> Void)?

  override func setNeedsStatusBarAppearanceUpdate() {
    super.setNeedsStatusBarAppearanceUpdate()
    onStatusBarUpdate?()
  }
}

/// Observes the Flutter window, including folding, rotation and Split View.
private final class SystemBarLayoutView: UIView, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  /// The last value sent, with NSNull for "no bar layout" so that state is
  /// sent once rather than on every layout pass.
  private var previous: NSObject?
  private var portraitLocked: Bool?

  override init(frame: CGRect) {
    super.init(frame: frame)
    if #available(iOS 27.1, *) {
      registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) {
        (view: SystemBarLayoutView, _: UITraitCollection) in
        view.setNeedsLayout()
      }
    }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  /// The only place the layout is measured. UIKit observes the reserved
  /// regions read here and lays out again when they change, which they do
  /// after launch and some time after folding (#6252). Every other trigger
  /// asks for a layout pass rather than measuring outside one.
  override func layoutSubviews() {
    super.layoutSubviews()
    publishLayout()
  }

  override func safeAreaInsetsDidChange() {
    super.safeAreaInsetsDidChange()
    setNeedsLayout()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    setNeedsLayout()
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    previous = nil
    setNeedsLayout()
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
    guard let window, let root = superview else { return }
    // The window can unfold before Flutter subscribes on first launch.
    // Track orientation using the same traits as the app delegate.
    let lockPortrait = prefersPortraitOnCompactDisplay(window)
    if portraitLocked != lockPortrait {
      portraitLocked = lockPortrait
      DispatchQueue.main.async { [weak self, weak window] in
        guard let window, self?.window === window else { return }
        window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        // A queued outer-display request may now refer to the inner display.
        if lockPortrait && prefersPortraitOnCompactDisplay(window) {
          window.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
        }
      }
    }
    // Read the regions on every pass, before Flutter listens too, so UIKit
    // is already observing them when the first value is sent.
    let occlusions = root.reservedRegions(kind: .occlusion)
      .filter(\.isActive).map(\.frame)
    guard sink != nil else { return }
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
    let fillsScreen = window.windowScene.map {
      windowFillsScreen(window.bounds.size, screen: $0.screen.bounds.size)
    } ?? true
    let top = systemBarRailTop(
      in: bounds, column: column, safeTop: insets.top, vertical: vertical,
      fillsScreen: fillsScreen,
      statusBarHidden: window.windowScene?.statusBarManager?.isStatusBarHidden ?? false,
      statusFrame: statusFrame, occlusions: occlusions)
    let value: NSDictionary = [
      "edge": vertical ? (left ? "left" : "right") : "horizontal",
      "top": top, "width": width,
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

/// Where the rail starts when the bar is vertical but UIKit reports no region
/// over the rail's column: the height of the status column on the folded Duo,
/// its tallest. iOS 27.3.1 has left that region out on a device (#6252).
let systemBarFallbackTop: CGFloat = 174

/// The top of the rail beside a vertical system bar. The occlusion region over
/// the rail's column gives it; a side status frame is a second source. Only a
/// source that starts at the top of the column is the status column itself:
/// the camera's region alone leaves the clock uncovered, and the status strip
/// a few points tall that the Duo reports across the whole width is not the
/// column either, so neither can stand in for a missing region. The fallback
/// is only for a window that fills its screen: a Split View pane can report a
/// vertical edge while the status column belongs to the other pane. It is also
/// only for a visible status bar: a photo viewer hides it beside the rail, and
/// UIKit keeps reporting the edge with no column left to clear.
func systemBarRailTop(
  in bounds: CGRect, column: CGRect, safeTop: CGFloat, vertical: Bool,
  fillsScreen: Bool, statusBarHidden: Bool, statusFrame: CGRect?, occlusions: [CGRect]
) -> CGFloat {
  var sources = occlusions
  if let frame = statusFrame, frame.width < bounds.width / 2 {
    sources.append(frame)
  }
  let overlapping = sources.filter { $0.intersects(column) }
  var top = overlapping.map(\.maxY).reduce(safeTop, max)
  let statusColumnFound = overlapping.contains { $0.minY <= column.minY + 1 }
  if vertical && fillsScreen && !statusBarHidden && !statusColumnFound {
    top = max(top, systemBarFallbackTop)
  }
  return min(top, bounds.height)
}

/// The compact, vertical-bar phone environment is the Duo's outer display.
/// A Split View pane on the inner display can share those traits, so the
/// window must also fill its screen; inner-display windows stay rotatable.
private func prefersPortraitOnCompactDisplay(_ window: UIWindow) -> Bool {
  guard #available(iOS 27.1, *) else { return false }
  let traits = window.traitCollection
  guard traits.userInterfaceIdiom == .phone,
    traits.horizontalSizeClass == .compact,
    traits.verticalBarEdge != .unspecified,
    let screen = window.windowScene?.screen
  else { return false }
  return windowFillsScreen(window.bounds.size, screen: screen.bounds.size)
}

/// Whether a window covers its whole screen, in either orientation. A Split
/// View or Slide Over window is narrower than the screen it sits on.
func windowFillsScreen(_ window: CGSize, screen: CGSize) -> Bool {
  func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1 }
  return (near(window.width, screen.width) && near(window.height, screen.height))
    || (near(window.width, screen.height) && near(window.height, screen.width))
}
