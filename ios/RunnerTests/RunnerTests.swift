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

  func testRetryRequiresMatchingEnergyAndSeries() {
    XCTAssertTrue(HealthExportHandler.matchesEnergy(saved: 300, hasSample: true, requested: 300))
    XCTAssertTrue(HealthExportHandler.matchesEnergy(saved: nil, hasSample: false, requested: nil))
    XCTAssertFalse(HealthExportHandler.matchesEnergy(saved: 300, hasSample: true, requested: 310))
    XCTAssertFalse(HealthExportHandler.matchesEnergy(saved: 300, hasSample: true, requested: nil))
    XCTAssertFalse(HealthExportHandler.matchesEnergy(saved: nil, hasSample: true, requested: nil))
    XCTAssertFalse(HealthExportHandler.matchesEnergy(saved: nil, hasSample: false, requested: 300))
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
