import VideoToolbox

/// Opts this process into the video decoders macOS ships but hands only to
/// apps that ask for them (issue #5211).
///
/// macOS has decoded VP9 since Big Sur, yet AVFoundation reports a VP9 track
/// as not decodable until the process calls
/// `VTRegisterSupplementalVideoDecoderIfAvailable`. Without that call a
/// YouTube download plays a black picture over its sound, and no poster can
/// be cut from it. The registration is process-wide, so one call covers the
/// video player, the transcoder and its frame extractor, and the species-ID
/// video scanner.
///
/// AV1 needs no call: where the hardware decodes it, AVFoundation already
/// uses it.
enum SupplementalVideoDecoders {
  /// The codecs registered at launch.
  static let codecs: [CMVideoCodecType] = [kCMVideoCodecType_VP9]

  /// How many times [registerAtLaunch] has run. Read by the test that pins
  /// the app delegate's call.
  private(set) static var launchRegistrations = 0

  /// Passes every codec in [codecs] to [register].
  static func register(using register: (CMVideoCodecType) -> Void) {
    codecs.forEach(register)
  }

  /// Registers the decoders with the system. Called from the app delegate's
  /// initializer; registering again is harmless.
  static func registerAtLaunch() {
    launchRegistrations += 1
    register(using: VTRegisterSupplementalVideoDecoderIfAvailable)
  }
}
