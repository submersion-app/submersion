/// Where a video whose original was asked for has got to, until its scan
/// is handed over (issue #6158).
sealed class OriginalScanState {
  const OriginalScanState();
}

/// Waiting for another original to download, or to be scanned.
class OriginalScanQueued extends OriginalScanState {
  const OriginalScanQueued();
}

/// Downloading; [progress] is 0 to 1, or null when the server did not say
/// how big the original is.
class OriginalScanDownloading extends OriginalScanState {
  const OriginalScanDownloading([this.progress]);

  final double? progress;
}

/// It could not be downloaded, and nothing was scanned.
class OriginalScanFailed extends OriginalScanState {
  const OriginalScanFailed();
}
