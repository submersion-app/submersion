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
}
