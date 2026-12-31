import Cocoa
import XCTest

@testable import Submersion

/// What opts the app into the VP9 decoder (issue #5211).
final class SupplementalVideoDecodersTests: XCTestCase {

  /// Nib loading creates the app delegate before it wakes the Flutter window,
  /// so registering in the initializer is what puts the decoder in place
  /// before Dart can open a video. A delegate that stopped registering would
  /// leave every VP9 video black with nothing else failing.
  func testCreatingTheAppDelegateRegistersTheDecoders() {
    let before = SupplementalVideoDecoders.launchRegistrations

    _ = AppDelegate()

    XCTAssertEqual(SupplementalVideoDecoders.launchRegistrations, before + 1)
  }
}
