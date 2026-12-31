part of 'local_file_resolver.dart';

/// Thumbnails [LocalFileResolver] serves from its own caches, and the
/// once-a-session look at the original behind them.
extension _CachedThumbnails on LocalFileResolver {
  /// A photo's thumbnail: the cached one when there is one, otherwise made
  /// from the original now and cached for next time (issue #3337).
  ///
  /// One size for every gallery, whatever [resolveThumbnail]'s target: the
  /// largest tiles draw it scaled up. Only the full-screen viewer, which
  /// calls [resolve], decodes the original.
  ///
  /// A hit never touches the original. On the bookmark and content URI paths
  /// that saves reading the whole file across a platform channel per tile;
  /// on a network share it saves the stat and the open.
  Future<MediaSourceData> _resolvePhotoThumbnail(
    MediaItem item,
    LocalThumbnailCache thumbnails, {
    required bool checksOrigin,
  }) async {
    final hit = await thumbnails.cached(item);
    if (hit != null && !item.isOrphaned) {
      if (checksOrigin) {
        _checkOriginOnce(item, hit, drop: () => thumbnails.remove(item));
      }
      return FileData(
        file: hit,
        originUntouched: true,
        servedFrom: ServedFrom.localDisk,
        servedTier: ServedTier.thumbnail,
      );
    }
    if (hit != null) {
      // An orphaned row: its original decides. A cache hit alone would skip
      // the tile's reconciliation, and the once-per-session check has
      // already run, so a file put back would never clear the flag this
      // session. The thumbnail it already has still serves, unless the
      // original is settled to be gone.
      FileData thumbnail({required bool originUntouched}) => FileData(
        file: hit,
        originUntouched: originUntouched,
        servedFrom: ServedFrom.localDisk,
        servedTier: ServedTier.thumbnail,
      );
      return await _checkOrphan(
            item,
            records: checksOrigin,
            whenBack: () async => thumbnail(originUntouched: false),
          ) ??
          thumbnail(originUntouched: true);
    }
    // Made under the thumbnail gate, which it shares with video posters
    // (issue #5587), and the original resolved inside its slot rather than
    // before it: on the bookmark and content URI paths the original is the
    // whole file in memory. Shared by the rows on one file, so each row
    // gets its own origin afterwards, as [resolve] gives it. Keyed as
    // [resolve] is rather than by the thumbnail's key: an Android picker
    // copy's rows each search the library their own way (issue #5400).
    final made = await _thumbnailGate.run(
      'photo\u0000${LocalFileResolver._gateKey(item)}',
      () async {
        MediaSourceData? original;
        final file = await thumbnails.generateFrom(item, () async {
          final resolved = original = await _resolveShared(item);
          return switch (resolved) {
            FileData(file: final f) => (file: f, bytes: null),
            BytesData(bytes: final b) => (file: null, bytes: b),
            NetworkData() || UnavailableData() || null => null,
          };
        });
        // No thumbnail (an undecodable file, a cache that cannot be
        // written): the original, decoded small by the tile, exactly as
        // before. Resolved here when this request joined the cache's own
        // generation for another row on the file.
        if (file == null) return original ?? await _resolveShared(item);
        return FileData(
          file: file,
          servedFrom: ServedFrom.localDisk,
          servedTier: ServedTier.thumbnail,
        );
      },
    );
    return _attributed(item, made);
  }

  /// [resolve] before its per-row origin rule: the answer every row on
  /// [item]'s file shares.
  Future<MediaSourceData?> _resolveShared(MediaItem item) =>
      _gate.run(LocalFileResolver._gateKey(item), () => _resolveInner(item));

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
    int maxDimension, {
    required bool checksOrigin,
  }) async {
    final hit = await posters.cached(item, maxDimension: maxDimension);
    if (hit != null) {
      if (!item.isOrphaned) {
        if (checksOrigin) {
          _checkOriginOnce(
            item,
            hit,
            drop: () => posters.remove(item),
            changed: () => posters.sourceChanged(item, hit),
          );
        }
        return _poster(hit, originUntouched: true);
      }
      // An orphaned row: its file decides, as for a photo.
      final answer = await _checkOrphan(
        item,
        records: checksOrigin,
        whenBack: () async {
          if (!await posters.sourceChanged(item, hit)) {
            return _poster(hit, originUntouched: false);
          }
          // Back, but not the video the poster was made from.
          await posters.remove(item);
          await _onThumbnailDropped?.call(item);
          return null;
        },
      );
      if (answer != null) return answer;
      // Unsettled, and the poster still serves, unless it was just dropped:
      // then a new one is made below.
      if (await posters.cached(item, maxDimension: maxDimension) != null) {
        return _poster(hit, originUntouched: true);
      }
    }
    final path = item.localPath;
    if (path == null || path.isEmpty) return null;
    // Under the gate photo thumbnails use (issue #5587): every tile on
    // screen used to start its own request against the share at once, each
    // on a native thread of its own, two tiles of one video two requests.
    // Past the gate's total budget the tile is told the poster is still
    // coming, which it can be tapped to wait for again; it is not handed
    // the movie icon, which would say there is no poster.
    return _thumbnailGate.run(
      'poster\u0000${VideoThumbnailService.keyFor(item)}\u0000$maxDimension',
      () async {
        // Inside the gate: the volume probe waits on a mount that has
        // stopped answering, and before the gate that wait had no budget.
        // Offline, there is no poster to make; the stand-in says why.
        if (!await _volumeOnlineOrAssumed(path)) return null;
        final bytes = await posters.generate(item, maxDimension: maxDimension);
        if (bytes == null) return null;
        return BytesData(
          bytes: bytes,
          servedFrom: ServedFrom.localDisk,
          servedTier: ServedTier.thumbnail,
        );
      },
    );
  }

  /// The tile of a row marked missing that still has its thumbnail, once its
  /// original is settled (issue #5589): [whenBack]'s answer when it is there,
  /// the missing-file one when it is gone. Null when that could not be
  /// settled, or not within [_orphanCheckWait]: the thumbnail then serves,
  /// marked untouched so the tile leaves the flag alone.
  ///
  /// Reads no original, on any path. Bounded by [_originGate], which two
  /// tiles of one row share a check under. An answer that came too late for
  /// the tile goes to [_onOriginChecked], unless [records] is false; such a
  /// check is shared only with its like, so no other tile's answer is lost.
  Future<MediaSourceData?> _checkOrphan(
    MediaItem item, {
    required bool records,
    required Future<MediaSourceData?> Function() whenBack,
  }) async {
    var late = false;
    try {
      final answer = await _originGate
          .run('orphan\u0000${item.id}\u0000$records', () async {
            final found = await _resolveInner(item, look: _Look.check);
            final gone =
                found is UnavailableData &&
                found.kind == UnavailableKind.notFound;
            if (found is UnavailableData && !gone) return null;
            final answer = gone
                ? await _attributed(item, found)
                : await whenBack();
            if (late && records) {
              await _onOriginChecked?.call(item, switch (answer) {
                UnavailableData(:final kind) => _verdictFor(item, kind),
                _ => VerifyResult.available,
              });
            }
            return answer;
          })
          .timeout(
            _orphanCheckWait,
            onTimeout: () {
              late = true;
              return null;
            },
          );
      if (answer case UnavailableData(kind: UnavailableKind.stillFetching)) {
        late = true;
        return null;
      }
      return answer;
    } on Object catch (e) {
      _log.debug('Orphan check failed for item ${item.id}', error: e);
      return null;
    }
  }

  /// What a video's tile shows without a poster: the movie-icon placeholder,
  /// or why there is nothing to show, from a stat and an open of the video
  /// at most (issue #5587).
  ///
  /// [resolve] would do, but on the bookmark and content URI paths it reads
  /// the whole video into memory to hand back as the movie icon's source.
  /// Under [_gate] like [resolve], keyed apart from it: the two do not give
  /// the same answer, and a tile joining a full read would still wait on it.
  /// No key of [LocalFileResolver._gateKey]'s starts with two NULs (an empty
  /// path and an empty ref give the row id), so this prefix cannot meet one.
  ///
  /// Never throws: the bookmark lookup reads secure storage, which can fail,
  /// and a failure here costs the tile its verdict, not the tile. It then
  /// gets the unread stand-in, which claims nothing about the file.
  Future<MediaSourceData> _videoStandIn(MediaItem item) async {
    try {
      final data = await _gate.run(
        '\u0000\u0000${LocalFileResolver._gateKey(item)}',
        () => _resolveInner(item, look: _Look.glance),
      );
      return await _attributed(item, data);
    } on Object catch (e) {
      _log.debug('Video stand-in failed for item ${item.id}', error: e);
      return _unreadStandIn(item.localPath);
    }
  }

  /// The movie icon's source for a video only a read could find: a row
  /// linked by bookmark or content URI. Marked untouched, since nothing
  /// looked at the file: the tile must neither clear nor set the row's
  /// missing flag on its strength. The verification sweep, which does read,
  /// decides that, as it does for these rows behind a cached thumbnail.
  ///
  /// The file is never opened: a video's tile draws an icon for it. Nor
  /// does it say where it was served from, since nothing was.
  FileData _unreadStandIn(String? localPath) =>
      FileData(file: File(localPath ?? ''), originUntouched: true);

  FileData _poster(File file, {required bool originUntouched}) => FileData(
    file: file,
    isPoster: true,
    originUntouched: originUntouched,
    servedFrom: ServedFrom.localDisk,
    servedTier: ServedTier.thumbnail,
  );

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
      //
      // Under [_originGate]: one of these per row served from a cache, all
      // at once, would take the file threads the cache reads with whenever
      // the share is slow (issue #5587). The whole look at the original runs
      // inside it, the modification-time stat as well as the probe; what
      // follows writes only to the database and the local cache.
      VerifyResult? found;
      var isThere = false;
      var isChanged = false;
      var looked = false;
      await _originGate.run(item.id, () async {
        final verdict = found = await probe(item);
        // A transient error can be a file that is there but would not open:
        // the sandboxed macOS build can stat a linked file by its path, but
        // not open it without its bookmark. Its modification time still
        // answers. One that cannot be stat'ed is a connection problem.
        isThere =
            verdict == VerifyResult.available ||
            (verdict == VerifyResult.transientError && await _isThere(item));
        isChanged = isThere && await changed();
        looked = true;
        return null;
      });
      // The gate stopped waiting: no finding, so a later render looks again.
      if (!looked) {
        _originChecked.remove(item.id);
        return;
      }
      final verdict = found;
      if (verdict == null) return;
      // Inconclusive, and it writes nothing: let a later render look again,
      // once the share is back. With no modification time in the poster's
      // key, this check is what notices a video replaced in place.
      if (verdict == VerifyResult.volumeOffline ||
          (verdict == VerifyResult.transientError && !isThere)) {
        _originChecked.remove(item.id);
        return;
      }
      await _onOriginChecked?.call(item, verdict);
      if (isChanged) {
        // Edited or replaced in place. The next request makes a new one.
        await drop();
        await _onThumbnailDropped?.call(item);
      }
    } on Object catch (e) {
      _log.debug('Origin check failed for item ${item.id}', error: e);
    }
  }

  /// Whether [item]'s file can be stat'ed by its path.
  Future<bool> _isThere(MediaItem item) async {
    final path = item.localPath ?? item.filePath;
    return path != null && path.isNotEmpty && await File(path).exists();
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
