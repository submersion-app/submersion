import AVFoundation
import QuickLookThumbnailing

/// Makes the poster for a local video file (issue #5211).
///
/// Quick Look goes first: it is what Finder shows, and it reads every format
/// the system has a thumbnailer for. It runs in a separate process, though,
/// so the decoders this app registers (see `SupplementalVideoDecoders`) never
/// reach it, and it fails at once on a VP9 video. When it hands back nothing,
/// the poster is cut from the file in this process with
/// `AVAssetImageGenerator`, which does see them.
///
/// Imports nothing from Flutter, so its tests also run outside the app host.
enum VideoPoster {
  /// Produces an image for a file no larger than the given dimension, or nil.
  /// May call back on any queue.
  typealias Source = (URL, Int, @escaping (CGImage?) -> Void) -> Void

  /// How far into a video the fallback frame is taken: near the start, but
  /// past the very first frame, which a fade-in leaves black.
  static let frameTime = CMTime(seconds: 1, preferredTimescale: 600)

  /// Calls [completion] with Quick Look's poster for [fileURL], else a frame
  /// grabbed from it, else nil. The file must stay readable (inside any
  /// security-scoped access) until [completion] runs.
  static func make(
    fileURL: URL, maxDimension: Int,
    quickLook: @escaping Source = quickLookThumbnail,
    frameGrab: @escaping Source = grabFrame,
    completion: @escaping (CGImage?) -> Void
  ) {
    quickLook(fileURL, maxDimension) { image in
      if let image = image {
        completion(image)
        return
      }
      frameGrab(fileURL, maxDimension, completion)
    }
  }

  /// The system thumbnail, the one Finder shows.
  static func quickLookThumbnail(
    _ fileURL: URL, _ maxDimension: Int, _ completion: @escaping (CGImage?) -> Void
  ) {
    let size = CGSize(width: maxDimension, height: maxDimension)
    let request = QLThumbnailGenerator.Request(
      fileAt: fileURL, size: size, scale: 1.0,
      representationTypes: .thumbnail)
    QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
      completion(rep?.cgImage)
    }
  }

  /// A frame decoded in this process, at [grabTime] into the video.
  static func grabFrame(
    _ fileURL: URL, _ maxDimension: Int, _ completion: @escaping (CGImage?) -> Void
  ) {
    let asset = AVURLAsset(url: fileURL)
    Task {
      let duration = (try? await asset.load(.duration)) ?? .invalid
      let generator = AVAssetImageGenerator(asset: asset)
      generator.appliesPreferredTrackTransform = true
      generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
      // The default tolerance snaps to the nearest keyframe, which in a
      // video with sparse keyframes is the first frame: the black one this
      // time is chosen to skip. Never earlier, and at most a second later.
      generator.requestedTimeToleranceBefore = .zero
      generator.requestedTimeToleranceAfter = frameTime
      let time = NSValue(time: grabTime(duration: duration))
      generator.generateCGImagesAsynchronously(forTimes: [time]) { _, image, _, _, _ in
        // The generator stops when released, so the handler holds it.
        withExtendedLifetime(generator) { completion(image) }
      }
    }
  }

  /// [frameTime], or the middle of a clip too short to reach past it.
  static func grabTime(duration: CMTime) -> CMTime {
    guard duration.isNumeric else { return frameTime }
    let half = CMTimeMultiplyByRatio(duration, multiplier: 1, divisor: 2)
    return CMTimeCompare(duration, CMTimeMultiply(frameTime, multiplier: 2)) < 0
      ? half : frameTime
  }
}
