@testable import Runner
import HealthKit
import UIKit
import XCTest

class RunnerTests: XCTestCase {
  private let bounds = CGRect(x: 0, y: 0, width: 466, height: 678)

  func testHiddenOrOffscreenStatusBarKeepsTheSideInset() {
    for frame in [CGRect.zero, CGRect(x: -72, y: 0, width: 72, height: 136)] {
      XCTAssertEqual(systemBarColumnWidth(in: bounds, left: false, inset: 54, statusFrame: frame), 54)
    }
  }

  func testStatusColumnUsesTheLocalEdgeInSplitView() {
    for left in [true, false] {
      let frame = CGRect(x: left ? 0 : 394, y: 0, width: 72, height: 136)
      XCTAssertEqual(systemBarColumnWidth(in: bounds, left: left, inset: 0, statusFrame: frame), 72)
      XCTAssertEqual(systemBarColumnWidth(in: bounds, left: !left, inset: 0, statusFrame: frame), 44)
    }
  }

  private let rightColumn = CGRect(x: 382, y: 0, width: 84, height: 678)

  private func railInsets(
    vertical: Bool = true, fillsScreen: Bool = true, statusBarHidden: Bool = false,
    safeTop: CGFloat = 0, statusFrame: CGRect? = nil, occlusions: [CGRect] = [],
    in area: CGRect? = nil
  ) -> (top: CGFloat, bottom: CGFloat) {
    systemBarRailInsets(
      in: area ?? bounds, column: rightColumn, safeTop: safeTop, vertical: vertical,
      fillsScreen: fillsScreen, statusBarHidden: statusBarHidden,
      statusFrame: statusFrame, occlusions: occlusions)
  }

  // A Split View pane can report a vertical edge whose status column sits
  // in the other pane, so nothing needs to be cleared above its rail.
  func testASplitViewPaneWithoutTheStatusColumnKeepsTheSafeAreaTop() {
    XCTAssertEqual(railInsets(fillsScreen: false, safeTop: 12).top, 12)
  }

  // The photo and video viewers hide the status bar beside the rail. UIKit
  // keeps reporting the vertical edge, and unfolded it reports no regions.
  func testAHiddenStatusBarLeavesNothingToFallBackFrom() {
    XCTAssertEqual(railInsets(statusBarHidden: true).top, 0)
  }

  // Without a reserved region nothing else is sure to lay the rail out again
  // when a viewer hides the status bar or gives it back.
  @MainActor
  func testHidingOrShowingTheStatusBarRefreshesTheRail() throws {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let root = scenes.flatMap(\.windows).compactMap(\.rootViewController).first
    let controller = try XCTUnwrap(root as? RunnerViewController)
    let refresh = controller.onStatusBarUpdate
    defer { controller.onStatusBarUpdate = refresh }
    XCTAssertNotNil(refresh)
    var refreshes = 0
    controller.onStatusBarUpdate = { refreshes += 1 }

    controller.setNeedsStatusBarAppearanceUpdate()

    XCTAssertEqual(refreshes, 1)
  }

  func testAHiddenStatusBarStillLeavesTheCameraToClear() {
    let camera = CGRect(x: 382, y: 0, width: 84, height: 82)
    XCTAssertEqual(railInsets(statusBarHidden: true, occlusions: [camera]).top, 82)
  }

  func testTheRailStartsBelowTheStatusColumnRegion() {
    let camera = CGRect(x: 399.67, y: 29.33, width: 37, height: 37)
    let column = CGRect(x: 382, y: 0, width: 84, height: 150)
    XCTAssertEqual(railInsets(occlusions: [camera, column]).top, 150)
  }

  // Issue #6252: the Duo reports a 2 pt status strip across the whole width.
  func testAFullWidthStatusStripDoesNotStandInForAMissingRegion() {
    let strip = CGRect(x: 0, y: 0, width: 466, height: 2)
    XCTAssertEqual(railInsets(statusFrame: strip).top, systemBarFallbackTop)
  }

  func testTheCameraAloneDoesNotStandInForTheStatusColumn() {
    let camera = CGRect(x: 399.67, y: 29.33, width: 37, height: 37)
    XCTAssertEqual(railInsets(occlusions: [camera]).top, systemBarFallbackTop)
  }

  func testARegionLeftOverFromTheOtherDisplayFallsBack() {
    let stale = CGRect(x: 0, y: 0, width: 82, height: 144)
    XCTAssertEqual(railInsets(occlusions: [stale]).top, systemBarFallbackTop)
  }

  func testASideStatusFrameInTheColumnSetsTheTop() {
    let side = CGRect(x: 394, y: 0, width: 72, height: 136)
    XCTAssertEqual(railInsets(statusFrame: side).top, 136)
  }

  func testAHorizontalBarKeepsTheSafeAreaTop() {
    XCTAssertEqual(railInsets(vertical: false, safeTop: 82).top, 82)
  }

  // Folded and turned clockwise, the camera is at the foot of the column.
  func testACameraAtTheBottomEndsTheRailWithoutMovingItsTop() {
    let camera = CGRect(x: 382, y: 596, width: 84, height: 82)
    let hidden = railInsets(statusBarHidden: true, occlusions: [camera])
    XCTAssertEqual(hidden.top, 0)
    XCTAssertEqual(hidden.bottom, 82)

    let visible = railInsets(occlusions: [camera])
    XCTAssertEqual(visible.top, systemBarFallbackTop)
    XCTAssertEqual(visible.bottom, 82)
  }

  func testTheRailTopNeverPassesTheBottomOfTheWindow() {
    let short = CGRect(x: 0, y: 0, width: 466, height: 100)
    XCTAssertEqual(railInsets(in: short).top, 100)
  }

  func testTheSystemBarKeepsItsSideInARightToLeftLanguage() {
    XCTAssertTrue(systemBarIsOnTheLeft(leading: true, direction: .leftToRight))
    XCTAssertFalse(systemBarIsOnTheLeft(leading: false, direction: .leftToRight))
    XCTAssertFalse(systemBarIsOnTheLeft(leading: true, direction: .rightToLeft))
    XCTAssertTrue(systemBarIsOnTheLeft(leading: false, direction: .rightToLeft))
  }

  func testASplitViewPaneDoesNotFillItsScreen() {
    let screen = CGSize(width: 951, height: 669)
    XCTAssertTrue(windowFillsScreen(screen, screen: screen))
    XCTAssertTrue(windowFillsScreen(CGSize(width: 669, height: 951), screen: screen))
    XCTAssertFalse(windowFillsScreen(CGSize(width: 470, height: 669), screen: screen))
    XCTAssertFalse(windowFillsScreen(CGSize(width: 669, height: 470), screen: screen))
  }

  /// The folded iPhone Duo has its camera at the top of the bar column in
  /// portrait and one landscape direction, and at the bottom in the other
  /// (#6253). A camera at the bottom ends the rail instead of starting it.
  func testAnObstructionReservesTheEndOfTheColumnItIsNearest() {
    let above = CGRect(x: 600, y: 29, width: 37, height: 37)
    let below = CGRect(x: 600, y: 400, width: 37, height: 37)

    let none = systemBarColumnInsets(height: 466, top: 20, obstructions: [])
    XCTAssertEqual(none.top, 20)
    XCTAssertEqual(none.bottom, 0)

    let camera = systemBarColumnInsets(height: 466, top: 20, obstructions: [above])
    XCTAssertEqual(camera.top, 66)
    XCTAssertEqual(camera.bottom, 0)

    let flipped = systemBarColumnInsets(height: 466, top: 20, obstructions: [below])
    XCTAssertEqual(flipped.top, 20)
    XCTAssertEqual(flipped.bottom, 66)

    let both = systemBarColumnInsets(height: 466, top: 0, obstructions: [above, below])
    XCTAssertEqual(both.top, 66)
    XCTAssertEqual(both.bottom, 66)
  }

  /// Every phone follows rotation, the folded iPhone Duo included (#6253).
  /// Run this on a folded Duo to cover it: only its outer display was locked.
  func testThePhoneWindowAllowsLandscape() throws {
    let scene = try XCTUnwrap(
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = try XCTUnwrap(scene.windows.first)
    // UIKit asks the delegate first, and reads Info.plist only without one.
    let app = UIApplication.shared
    let allowed =
      app.delegate?.application?(app, supportedInterfaceOrientationsFor: window)
      ?? app.supportedInterfaceOrientations(for: window)
    XCTAssertTrue(allowed.contains([.portrait, .landscapeLeft, .landscapeRight]))
  }
}

/// What a failed read of a linked file reports (issue #5589).
class BookmarkFactsTests: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("BookmarkFacts-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try FileManager.default.removeItem(at: folder)
  }

  private func write(_ name: String) throws -> URL {
    let file = folder.appendingPathComponent(name)
    try Data([1, 2, 3]).write(to: file)
    return file
  }

  func testADeletedFileReportsItsCodeAndWhereItWas() throws {
    let file = try write("reef.jpg")
    let blob = try file.bookmarkData()
    try FileManager.default.removeItem(at: file)

    var stale = false
    XCTAssertThrowsError(
      try URL(resolvingBookmarkData: blob, bookmarkDataIsStale: &stale)
    ) { error in
      let facts = BookmarkFacts.details(of: error, blob: blob)
      XCTAssertEqual(facts["domain"] as? String, NSCocoaErrorDomain)
      XCTAssertEqual(facts["code"] as? Int, NSFileNoSuchFileError)
      XCTAssertEqual((facts["path"] as? String)?.hasSuffix("/reef.jpg"), true)
      checkVolume(facts)
    }
  }

  private func checkVolume(_ facts: [String: Any]) {
    XCTAssertNil(facts["volumeIsMounted"])
  }

  func testAnUnderlyingPosixCodeIsReported() {
    let pipe = NSError(domain: NSPOSIXErrorDomain, code: Int(EPIPE))
    let error = NSError(
      domain: NSCocoaErrorDomain, code: NSFileReadUnknownError,
      userInfo: [NSUnderlyingErrorKey: pipe])

    let facts = BookmarkFacts.details(of: error, blob: Data())

    XCTAssertEqual(facts["code"] as? Int, NSFileReadUnknownError)
    XCTAssertEqual(facts["posixCode"] as? Int, Int(EPIPE))
    XCTAssertNil(facts["path"])
  }

  func testOpensAFileThatIsThere() throws {
    XCTAssertNoThrow(try BookmarkFacts.open(try write("reef.jpg")))
  }

  func testAFileThatRefusesAccessSaysSo() throws {
    let file = try write("locked.jpg")
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)

    XCTAssertThrowsError(try BookmarkFacts.open(file)) { error in
      let facts = BookmarkFacts.details(of: error, blob: Data())
      XCTAssertEqual(facts["posixCode"] as? Int, Int(EACCES))
    }
  }
}

final class DiveEnergySampleTests: XCTestCase {
  func testEnergyPermissionDoesNotDenyWorkoutOnlyWrites() {
    for energy in [true, false] {
      for needs in [true, false] {
        XCTAssertEqual(HealthExportHandler.permissionError(workouts: false, energy: energy,
          needsEnergy: needs), "notAuthorized")
        XCTAssertEqual(HealthExportHandler.permissionError(workouts: true, energy: energy,
          needsEnergy: needs), needs && !energy ? "energyNotAuthorized" : nil)
      }
    }
  }

  func testDeletingNeedsWorkoutPermissionOnlyWhileAWorkoutIsLeft() {
    func error(hasWorkout: Bool, workouts: Bool, energy: Bool, needsEnergy: Bool) -> String? {
      HealthExportHandler.deletionError(
        hasWorkout: hasWorkout, workouts: workouts, energy: energy, needsEnergy: needsEnergy)
    }
    XCTAssertEqual(
      error(hasWorkout: true, workouts: false, energy: true, needsEnergy: false), "notAuthorized")
    XCTAssertNil(error(hasWorkout: false, workouts: false, energy: false, needsEnergy: false))
    XCTAssertNil(error(hasWorkout: false, workouts: false, energy: true, needsEnergy: true))
    XCTAssertEqual(
      error(hasWorkout: false, workouts: false, energy: false, needsEnergy: true),
      "energyNotAuthorized")
  }

  func testARefusedRequestAsksAgainWhileAnyCoreTypeIsUnasked() {
    let asksAgain = HealthExportHandler.asksCoreAlone
    // Workouts were allowed before energy was saved.
    XCTAssertTrue(asksAgain(true, [.sharingAuthorized, .notDetermined]))
    XCTAssertTrue(asksAgain(true, [.notDetermined, .notDetermined]))
    XCTAssertFalse(asksAgain(true, [.sharingAuthorized, .sharingDenied]))
    XCTAssertFalse(asksAgain(false, [.sharingAuthorized, .notDetermined]))
  }

  func testRetryRequiresMatchingEnergyAndSeries() {
    XCTAssertTrue(HealthExportHandler.matchesEnergy(saved: 300, hasSample: true, requested: 300))
    XCTAssertTrue(HealthExportHandler.matchesEnergy(saved: nil, hasSample: false, requested: nil))
    XCTAssertFalse(HealthExportHandler.matchesEnergy(saved: 300, hasSample: true, requested: 310))
    XCTAssertFalse(HealthExportHandler.matchesEnergy(saved: 300, hasSample: true, requested: nil))
    XCTAssertFalse(HealthExportHandler.matchesEnergy(saved: nil, hasSample: true, requested: nil))
    XCTAssertFalse(HealthExportHandler.matchesEnergy(saved: nil, hasSample: false, requested: 300))
  }

  func testANewerWorkoutIsKeptOnlyForANewerDiveOrTheSameCalories() {
    XCTAssertTrue(HealthExportHandler.keepsSaved(
      savedDiveVersion: 9, diveVersion: 5, energyMatches: false))
    XCTAssertTrue(HealthExportHandler.keepsSaved(
      savedDiveVersion: 5, diveVersion: 5, energyMatches: true))
    XCTAssertFalse(HealthExportHandler.keepsSaved(
      savedDiveVersion: 5, diveVersion: 5, energyMatches: false))
    XCTAssertFalse(HealthExportHandler.keepsSaved(
      savedDiveVersion: 4, diveVersion: 5, energyMatches: false))
  }

  func testDeletingNeedsEnergyOnlyWhereSomeMayBeLeft() {
    XCTAssertTrue(HealthExportHandler.deletionNeedsEnergy(
      hasWorkout: false, workoutHasEnergy: false, mayHoldEnergy: true))
    XCTAssertFalse(HealthExportHandler.deletionNeedsEnergy(
      hasWorkout: false, workoutHasEnergy: false, mayHoldEnergy: false))
    XCTAssertTrue(HealthExportHandler.deletionNeedsEnergy(
      hasWorkout: true, workoutHasEnergy: true, mayHoldEnergy: false))
    XCTAssertFalse(HealthExportHandler.deletionNeedsEnergy(
      hasWorkout: true, workoutHasEnergy: false, mayHoldEnergy: true))
  }

  func testEnergyNoWorkoutAccountsForGoesBeforeNewEnergyIsSaved() {
    XCTAssertTrue(HealthExportHandler.clearsEnergyFirst(
      savesEnergy: true, workoutHasEnergy: false))
    // Still counted by its workout until the new one is saved.
    XCTAssertFalse(HealthExportHandler.clearsEnergyFirst(
      savesEnergy: true, workoutHasEnergy: true))
    // Removed after the save instead.
    XCTAssertFalse(HealthExportHandler.clearsEnergyFirst(
      savesEnergy: false, workoutHasEnergy: false))
  }

  func testTheReplyNamesTheEnergyOfTheWorkoutHealthHas() {
    let none = HealthExportHandler.savedReply(uuid: "a", hasSample: false, kcal: nil)
    XCTAssertEqual(none["uuid"] as? String, "a")
    XCTAssertEqual(none["holdsEnergy"] as? Bool, false)
    XCTAssertNil(none["activeKilocalories"])
    let some = HealthExportHandler.savedReply(uuid: "b", hasSample: true, kcal: 300.5)
    XCTAssertEqual(some["holdsEnergy"] as? Bool, true)
    XCTAssertEqual(some["activeKilocalories"] as? Double, 300.5)
  }

  func testLeftoverEnergyGoesOnlyWhenTheWorkoutHasNone() {
    let clears = HealthExportHandler.clearsLeftoverEnergy
    XCTAssertTrue(clears(false, false, true))
    // Kept for a later edit of the dive, calories included.
    XCTAssertFalse(clears(false, true, true))
    XCTAssertFalse(clears(true, true, true))
    XCTAssertFalse(clears(false, false, false))
  }

  func testVersionsCompareAsHealthStoresThem() {
    let version: Int64 = 1_798_690_377_347_000_000
    let stored = HealthExportHandler.storedVersion
    XCTAssertEqual(stored(7), 7)
    XCTAssertEqual(stored(version), stored(version + 1))
    XCTAssertGreaterThan(stored(version + 1024), stored(version))
    XCTAssertEqual(stored(stored(version)), stored(version))
    XCTAssertEqual(stored(.max), .max)
  }

  func testActiveEnergyUsesTheWholeDiveAndStableIdentity() throws {
    let start = Date(timeIntervalSince1970: 1700000000)
    let end = start.addingTimeInterval(2400)
    func sample(_ value: Double, _ version: Int64) -> HKQuantitySample? {
      HealthExportHandler.energySample(value, start: start, end: end, diveId: "fixture", version: version)
    }
    let first = try XCTUnwrap(sample(275.6, 1))
    let next = try XCTUnwrap(sample(310, 2))
    XCTAssertEqual(first.quantityType.identifier, HKQuantityTypeIdentifier.activeEnergyBurned.rawValue)
    XCTAssertEqual(first.quantity.doubleValue(for: .kilocalorie()), 275.6, accuracy: 0.001)
    XCTAssertEqual(first.startDate, start)
    XCTAssertEqual(first.endDate, end)
    XCTAssertEqual(first.metadata?[HKMetadataKeySyncIdentifier] as? String, "submersion.activeEnergy.fixture")
    XCTAssertEqual(next.metadata?[HKMetadataKeySyncIdentifier] as? String, "submersion.activeEnergy.fixture")
    XCTAssertEqual(next.metadata?[HKMetadataKeySyncVersion] as? NSNumber, 2)
    for bad in [0.0, -1.0, .nan, .infinity] { XCTAssertNil(sample(bad, 1)) }
    XCTAssertNil(HealthExportHandler.energySample(1, start: end, end: start, diveId: "fixture", version: 1))
  }
}
