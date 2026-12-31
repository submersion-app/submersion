@testable import Runner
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

  private func railTop(
    vertical: Bool = true, fillsScreen: Bool = true, statusBarHidden: Bool = false,
    safeTop: CGFloat = 0, statusFrame: CGRect? = nil, occlusions: [CGRect] = [],
    in area: CGRect? = nil
  ) -> CGFloat {
    systemBarRailTop(
      in: area ?? bounds, column: rightColumn, safeTop: safeTop, vertical: vertical,
      fillsScreen: fillsScreen, statusBarHidden: statusBarHidden,
      statusFrame: statusFrame, occlusions: occlusions)
  }

  // A Split View pane can report a vertical edge whose status column sits
  // in the other pane, so nothing needs to be cleared above its rail.
  func testASplitViewPaneWithoutTheStatusColumnKeepsTheSafeAreaTop() {
    XCTAssertEqual(railTop(fillsScreen: false, safeTop: 12), 12)
  }

  // The photo and video viewers hide the status bar beside the rail. UIKit
  // keeps reporting the vertical edge, and unfolded it reports no regions.
  func testAHiddenStatusBarLeavesNothingToFallBackFrom() {
    XCTAssertEqual(railTop(statusBarHidden: true), 0)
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
    XCTAssertEqual(railTop(statusBarHidden: true, occlusions: [camera]), 82)
  }

  func testTheRailStartsBelowTheStatusColumnRegion() {
    let camera = CGRect(x: 399.67, y: 29.33, width: 37, height: 37)
    let column = CGRect(x: 382, y: 0, width: 84, height: 150)
    XCTAssertEqual(railTop(occlusions: [camera, column]), 150)
  }

  // Issue #6252: the Duo reports a 2 pt status strip across the whole width.
  func testAFullWidthStatusStripDoesNotStandInForAMissingRegion() {
    let strip = CGRect(x: 0, y: 0, width: 466, height: 2)
    XCTAssertEqual(railTop(statusFrame: strip), systemBarFallbackTop)
  }

  func testTheCameraAloneDoesNotStandInForTheStatusColumn() {
    let camera = CGRect(x: 399.67, y: 29.33, width: 37, height: 37)
    XCTAssertEqual(railTop(occlusions: [camera]), systemBarFallbackTop)
  }

  func testARegionLeftOverFromTheOtherDisplayFallsBack() {
    let stale = CGRect(x: 0, y: 0, width: 82, height: 144)
    XCTAssertEqual(railTop(occlusions: [stale]), systemBarFallbackTop)
  }

  func testASideStatusFrameInTheColumnSetsTheTop() {
    let side = CGRect(x: 394, y: 0, width: 72, height: 136)
    XCTAssertEqual(railTop(statusFrame: side), 136)
  }

  func testAHorizontalBarKeepsTheSafeAreaTop() {
    XCTAssertEqual(railTop(vertical: false, safeTop: 82), 82)
  }

  func testTheRailTopNeverPassesTheBottomOfTheWindow() {
    let short = CGRect(x: 0, y: 0, width: 466, height: 100)
    XCTAssertEqual(railTop(in: short), 100)
  }

  func testTheSystemBarKeepsItsSideInARightToLeftLanguage() {
    XCTAssertTrue(systemBarIsOnTheLeft(leading: true, direction: .leftToRight))
    XCTAssertFalse(systemBarIsOnTheLeft(leading: false, direction: .leftToRight))
    XCTAssertFalse(systemBarIsOnTheLeft(leading: true, direction: .rightToLeft))
    XCTAssertTrue(systemBarIsOnTheLeft(leading: false, direction: .rightToLeft))
  }

  func testOnlyAFullScreenWindowCountsAsTheOuterDisplay() {
    let screen = CGSize(width: 466, height: 678)
    XCTAssertTrue(windowFillsScreen(screen, screen: screen))
    XCTAssertTrue(windowFillsScreen(CGSize(width: 678, height: 466), screen: screen))
    // Split View panes on the unfolded inner display, in both orientations.
    let inner = CGSize(width: 951, height: 669)
    XCTAssertFalse(windowFillsScreen(CGSize(width: 470, height: 669), screen: inner))
    XCTAssertFalse(windowFillsScreen(CGSize(width: 669, height: 470), screen: inner))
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
