/// The version of a server video to play or scan (issue #6158).
enum VideoVersion {
  /// The copy the server made for playback: Immich's encoded copy, a
  /// Synology shared album's conversion.
  smaller,

  /// The file that was uploaded, which can be several GB.
  original,
}

/// When a video opens at its original on this device. Stored by name.
enum PlayOriginals { never, onWifi, always }

/// How long each version of a server video is in bytes, where the server
/// said, and whether it refuses the original.
class VideoVersionSizes {
  const VideoVersionSizes({
    this.smaller,
    this.original,
    this.originalRefused = false,
  });

  final int? smaller;
  final int? original;

  /// The server will not hand out the original: a key without the download
  /// permission, a share with downloads off.
  final bool originalRefused;

  /// Whether there are two versions to choose from. A server that made no
  /// smaller copy serves the original for both, which the equal lengths
  /// give away. An unknown length still offers the choice, without a size.
  bool get offersChoice =>
      !originalRefused && (smaller == null || smaller != original);

  @override
  bool operator ==(Object other) =>
      other is VideoVersionSizes &&
      other.smaller == smaller &&
      other.original == original &&
      other.originalRefused == originalRefused;

  @override
  int get hashCode => Object.hash(smaller, original, originalRefused);
}
