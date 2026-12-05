part of 'media_viewer_page.dart';

/// What the viewer tells the profile pop-out (issue #5339).
extension _ViewerPopOut on _MediaViewerPageState {
  /// Wraps [child] so the profile pop-out follows [item]: its dive, and its
  /// moment on that dive ([momentSeconds], null when it has none), which a
  /// playing video carries on with its playback, up to [profileLength].
  Widget _reportToPopOut(
    MediaItem item, {
    required int? momentSeconds,
    required int profileLength,
    required Widget child,
  }) => PopOutMediaReporter(
    diveId: item.diveId,
    momentSeconds: momentSeconds,
    maxSeconds: profileLength > 0 ? profileLength : null,
    playback: item.isVideo ? _videoControllers[item.id] : null,
    position: () => _videoControllers[item.id]?.value.position ?? Duration.zero,
    child: child,
  );
}
