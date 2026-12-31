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

/// It could not be downloaded, or, when [unreadable], it is here and this
/// device cannot decode it. Nothing was scanned, and what was found before
/// is still there.
class OriginalScanFailed extends OriginalScanState {
  const OriginalScanFailed({this.unreadable = false});

  final bool unreadable;
}
