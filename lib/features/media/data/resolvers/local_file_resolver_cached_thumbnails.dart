part of 'local_file_resolver.dart';

/// Thumbnails [LocalFileResolver] serves from its own caches, and the
/// once-a-session look at the original behind them.
extension _CachedThumbnails on LocalFileResolver {
  /// A video's poster frame, or null to fall through to [resolve].
  ///
  /// A poster made before is served without touching the video (issue
  /// #5546): no stat, no bookmark, so a video on a network share shows its
  /// poster while the share is unmounted, and does not wait on one that is
  /// mounted but slow. The original is looked at afterwards, off the tile's
  /// path, as a photo's is behind its cached thumbnail.
  ///
  /// Making a poster does read the video, so it is not attempted on a volume
  /// that is offline: the tile gets the offline placeholder from [resolve]
  /// until the share is back.
  Future<MediaSourceData?> _resolveVideoPoster(
    MediaItem item,
    VideoThumbnailService posters,
    int maxDimension,
  ) async {
    final hit = await posters.cached(item, maxDimension: maxDimension);
    if (hit != null) {
      if (!item.isOrphaned) {
        _checkOriginOnce(
          item,
          hit,
          drop: () => posters.remove(item),
          changed: () => posters.sourceChanged(item, hit),
        );
        return _poster(hit, originUntouched: true);
      }
      // An orphaned row: its file decides, as for a photo, since the
      // once-a-session check has already run and a file put back would not
      // clear the flag until the next one. A stat and an open answer that
      // here; [resolve] would read the whole video through its bookmark.
      final verdict = await _probeOrNull(item);
      if (verdict != VerifyResult.available &&
          verdict != VerifyResult.transientError) {
        return null;
      }
      if (!await posters.sourceChanged(item, hit)) {
        return _poster(hit, originUntouched: false);
      }
      // Back, but not the video the poster was made from: make a new one.
      await posters.remove(item);
      await _onThumbnailDropped?.call(item);
    }
    final path = item.localPath;
    if (path == null || path.isEmpty) return null;
    if (!await _volumeOnlineOrAssumed(path)) return null;
    final bytes = await posters.generate(item, maxDimension: maxDimension);
    if (bytes == null) return null;
    return BytesData(
      bytes: bytes,
      servedFrom: ServedFrom.localDisk,
      servedTier: ServedTier.thumbnail,
    );
  }

  FileData _poster(File file, {required bool originUntouched}) => FileData(
    file: file,
    isPoster: true,
    originUntouched: originUntouched,
    servedFrom: ServedFrom.localDisk,
    servedTier: ServedTier.thumbnail,
  );

  Future<VerifyResult?> _probeOrNull(MediaItem item) async {
    try {
      return await probe(item);
    } on Object catch (e) {
      _log.debug('Probe failed for item ${item.id}', error: e);
      return null;
    }
  }

  /// Looks at [item]'s original behind the cached [thumbnail] just served,
  /// off the tile's critical path and once per row. [drop] deletes the
  /// cached thumbnail when the original has changed since it was made, as
  /// [changed] tells it (by default, modified after the thumbnail).
  void _checkOriginOnce(
    MediaItem item,
    File thumbnail, {
    required Future<void> Function() drop,
    Future<bool> Function()? changed,
  }) {
    if (!_originChecked.add(item.id)) return;
    unawaited(
      _checkOrigin(item, drop, changed ?? () => _changedSince(item, thumbnail)),
    );
  }

  Future<void> _checkOrigin(
    MediaItem item,
    Future<void> Function() drop,
    Future<bool> Function() changed,
  ) async {
    try {
      // A stat and an open, no read. Null for a row only a read could
      // settle (a bookmark with no usable path): those are left to the
      // verification sweep, since reading the file is the cost being saved.
      final verdict = await probe(item);
      if (verdict == null) return;
      // Inconclusive, and it writes nothing: let a later render look again,
      // once the share is back. With no modification time in the poster's
      // key, this check is what notices a video replaced in place.
      if (verdict == VerifyResult.volumeOffline) {
        _originChecked.remove(item.id);
        return;
      }
      await _onOriginChecked?.call(item, verdict);
      // A transient error is a file that is there but would not open: the
      // sandboxed macOS build can stat a linked file by its path, but not
      // open it without its bookmark. Its modification time still answers.
      final present =
          verdict == VerifyResult.available ||
          verdict == VerifyResult.transientError;
      if (present && await changed()) {
        // Edited or replaced in place. The next request makes a new one.
        await drop();
        await _onThumbnailDropped?.call(item);
      }
    } on Object catch (e) {
      _log.debug('Origin check failed for item ${item.id}', error: e);
    }
  }

  /// Whether [item]'s file was modified after [thumbnail] was written.
  Future<bool> _changedSince(MediaItem item, File thumbnail) async {
    final localPath = item.localPath ?? item.filePath;
    if (localPath == null || localPath.isEmpty) return false;
    try {
      final original = await File(localPath).lastModified();
      return original.isAfter(await thumbnail.lastModified());
    } on FileSystemException {
      return false;
    }
  }
}
