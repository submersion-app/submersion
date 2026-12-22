import AVFoundation
import VideoToolbox
import XCTest

@testable import Submersion

/// Posters for local videos, and the VP9 decoder they depend on (issue #5211).
///
/// Imports nothing from Flutter, so the file also runs outside the app host.
class VideoPosterTests: XCTestCase {

  private static let fixtures = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("Fixtures")

  private func image(width: Int = 4, height: Int = 4) -> CGImage {
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return context.makeImage()!
  }

  /// Runs [VideoPoster.make] with the given sources and waits for its answer.
  private func poster(
    quickLook: @escaping VideoPoster.Source,
    frameGrab: @escaping VideoPoster.Source
  ) -> CGImage? {
    let done = expectation(description: "poster")
    var poster: CGImage?
    VideoPoster.make(
      fileURL: URL(fileURLWithPath: "/clip.mp4"), maxDimension: 64,
      quickLook: quickLook, frameGrab: frameGrab
    ) {
      poster = $0
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
    return poster
  }

  /// Cuts a real frame from a fixture with the production frame grabber.
  private func grabbedFrame(_ fixture: String, maxDimension: Int = 64) async -> CGImage? {
    await withCheckedContinuation { done in
      VideoPoster.grabFrame(Self.fixtures.appendingPathComponent(fixture), maxDimension) {
        done.resume(returning: $0)
      }
    }
  }

  // MARK: - Quick Look first, then a frame grabbed in this process

  func testQuickLookPosterIsUsedWithoutGrabbingAFrame() {
    let quickLookImage = image()
    var grabbed = false
    let result = poster(
      quickLook: { _, _, completion in completion(quickLookImage) },
      frameGrab: { _, _, completion in
        grabbed = true
        completion(nil)
      })
    XCTAssertTrue(result === quickLookImage)
    XCTAssertFalse(grabbed)
  }

  func testFrameIsGrabbedWhenQuickLookHasNoPoster() {
    let grabbedImage = image()
    var asked: (URL, Int)?
    let result = poster(
      quickLook: { _, _, completion in completion(nil) },
      frameGrab: { url, maxDimension, completion in
        asked = (url, maxDimension)
        completion(grabbedImage)
      })
    XCTAssertTrue(result === grabbedImage)
    XCTAssertEqual(asked?.0.path, "/clip.mp4")
    XCTAssertEqual(asked?.1, 64)
  }

  func testNoPosterWhenNeitherSourceHasOne() {
    XCTAssertNil(
      poster(
        quickLook: { _, _, completion in completion(nil) },
        frameGrab: { _, _, completion in completion(nil) }))
  }

  // MARK: - Where in the video the frame is taken

  func testFrameIsTakenOneSecondIntoALongVideo() {
    let time = VideoPoster.grabTime(duration: CMTime(seconds: 570, preferredTimescale: 600))
    XCTAssertEqual(time.seconds, 1, accuracy: 0.001)
  }

  func testFrameIsTakenHalfwayThroughAClipShorterThanTwoSeconds() {
    let time = VideoPoster.grabTime(duration: CMTime(seconds: 1, preferredTimescale: 600))
    XCTAssertEqual(time.seconds, 0.5, accuracy: 0.001)
  }

  func testFrameIsTakenOneSecondInWhenTheDurationIsUnknown() {
    XCTAssertEqual(VideoPoster.grabTime(duration: .invalid).seconds, 1, accuracy: 0.001)
    XCTAssertEqual(VideoPoster.grabTime(duration: .indefinite).seconds, 1, accuracy: 0.001)
  }

  // MARK: - Real files

  func testGrabsAFrameFromAnH264Clip() async throws {
    let grabbed = await grabbedFrame("poster_h264.mp4")
    let frame = try XCTUnwrap(grabbed)
    XCTAssertLessThanOrEqual(max(frame.width, frame.height), 64)
    XCTAssertGreaterThan(frame.width, 0)
  }

  /// Where the system decodes VP9 in hardware (every Apple silicon Mac, once
  /// the app has registered the decoder) a VP9 clip gets a poster.
  ///
  /// Elsewhere nothing is asserted about the frame, only that the grab comes
  /// back. A Mac may still decode VP9 in software, and a virtual machine's
  /// answers about decoding need not match what decoding does: a version of
  /// this test keyed on AVFoundation's track check failed on the CI runner.
  func testGrabsAFrameFromAVP9ClipWhereTheSystemDecodesVP9() async {
    SupplementalVideoDecoders.register(using: VTRegisterSupplementalVideoDecoderIfAvailable)
    let frame = await grabbedFrame("poster_vp9.mp4")
    let hardware = VTIsHardwareDecodeSupported(kCMVideoCodecType_VP9)
    // A pass says nothing about which branch ran, so the log does.
    print("VideoPosterTests: VP9 hardware decode: \(hardware), poster: \(frame != nil)")
    if hardware {
      XCTAssertNotNil(frame, "VP9 decodes in hardware here, so the clip must give a poster")
    }
  }

  // MARK: - Which decoders the app opts into

  func testRegistersTheVP9Decoder() {
    var registered: [CMVideoCodecType] = []
    SupplementalVideoDecoders.register { registered.append($0) }
    XCTAssertEqual(registered, [kCMVideoCodecType_VP9])
  }
}
