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
