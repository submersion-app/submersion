import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/resolvers/media_fetch_gate.dart';
import 'package:submersion/features/media/domain/services/diagnostic_probe.dart';
import 'package:submersion/features/media/data/services/bookmark_refresh.dart';
import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';
import 'package:submersion/features/media/data/services/local_failure.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';
import 'package:submersion/features/media/data/services/local_thumbnail_cache.dart';
import 'package:submersion/features/media/data/services/picked_media_gallery_link.dart';
import 'package:submersion/features/media/data/services/missing_file_check.dart';
import 'package:submersion/features/media/data/services/video_thumbnail_service.dart';
import 'package:submersion/features/media/data/services/volume_status.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';

part 'local_file_resolver_cached_thumbnails.dart';
part 'local_file_resolver_evidence.dart';

/// How long a mount-root probe is trusted before it is re-run (#1182).
///
/// Short because the cost of being wrong is a stale "volume offline" tile
/// after the user reconnects a share; long enough that one grid fling does
/// not re-probe. See [VolumeStatus.newExpiringProbe].
const Duration kVolumeProbeTtl = Duration(seconds: 5);

/// Ceiling on simultaneous local-file resolutions.
///
/// Higher than the media store's cap: a local stat is microseconds against a
/// healthy disk, so this is not a throughput throttle. It exists for the one
/// case the volume memo cannot cover -- a mount that is PRESENT but hung,
/// where the root probe succeeds and every per-file stat behind it still
/// parks a `dart:io` pool thread until the mount's own timeout.
const int kLocalResolveConcurrency = 8;

/// How many photo thumbnails and video posters are made from originals at
/// once, together (issue #5587).
///
/// Each one reads a whole original and decodes or renders it, so this is a
/// memory bound as well as a bound on the requests put to a network share.
/// Shared by photos and posters because on a share they compete for the
/// same connection: a poster cap that photos could not see, or the reverse,
/// would let either flood it. Tiles beyond it wait their turn, newest first.
const int kLocalThumbnailConcurrency = 4;

/// How many looks at originals behind cached thumbnails run at once.
///
/// Background work, one per row served from a cache, so a screenful of
/// cached tiles on a slow share asks it dozens of times at once. Each look
/// is a stat and an open that parks a `dart:io` thread until the share
/// answers, and those are the threads that read the cached thumbnails off
/// the local disk (issue #5587). Two keeps the work moving without letting
/// it crowd out the tiles.
const int kLocalOriginCheckConcurrency = 2;

/// How long the tile of a row marked missing waits to learn whether its
/// original is back before it shows the thumbnail it has (issue #5589).
const Duration kOrphanCheckWait = Duration(seconds: 2);

/// Resolves [MediaSourceType.localFile] items across all platforms.
///
/// Per-platform behavior:
///   * Desktop (macOS native, Windows, Linux): reads [MediaItem.localPath]
///     directly via dart:io and returns [FileData].
///   * iOS / macOS (sandboxed): reads [MediaItem.bookmarkRef] from the
///     bookmark keychain via [LocalBookmarkStorage], reads the file bytes
///     via [LocalMediaPlatform.readBookmarkBytes] (which manages the
///     security-scoped resource lifecycle natively — start access, read,
///     release on the same call), and returns [BytesData]. Returning
///     [BytesData] here (rather than [FileData] from a resolved bookmark
///     handle) keeps the security-scope ownership self-contained and
///     avoids leaking native handles when callers forget to release them.
///   * Android: reads [MediaItem.bookmarkRef] as a content URI string,
///     calls [LocalMediaPlatform.readUriBytes], and returns [BytesData].
///
/// The Phase 1 stub fell back to [UnavailableData] on iOS / Android; this
/// promotion replaces that with the full bookmark / URI flow.
class LocalFileResolver
    implements
        MediaSourceResolver,
        UncheckedThumbnailResolver,
        DiagnosticProbe {
  final LocalBookmarkStorage _bookmarkStorage;
  final LocalMediaPlatform _platform;

  LocalFileResolver({
    required LocalBookmarkStorage bookmarkStorage,
    required LocalMediaPlatform platform,
    VideoThumbnailService? videoThumbnails,
    VolumeStatus? volumeStatus,
    Duration volumeProbeTtl = kVolumeProbeTtl,
    DateTime Function()? clock,
    MediaFetchGate? gate,
    MediaFetchGate? thumbnailGate,
    MediaFetchGate? originGate,
    bool Function()? usesSecurityScopedBookmarks,
    Future<String?> Function()? localDeviceId,
    Future<String?> Function(String deviceId)? deviceLabel,
    bool Function()? readsContentUris,
    bool Function()? isWeb,
    Future<MediaSourceData?> Function(MediaItem item)? findInLibrary,
    Future<MediaSourceData?> Function(MediaItem item)? relinkPickerCopy,
    LocalThumbnailCache? thumbnails,
    Future<void> Function(MediaItem item, VerifyResult verdict)?
    onOriginChecked,
    Future<void> Function(MediaItem item)? onThumbnailDropped,
    MissingFileCheck? missingCheck,
    Future<void> Function(String path)? openFile,
    Duration orphanCheckWait = kOrphanCheckWait,
  }) : _bookmarkStorage = bookmarkStorage,
       _platform = platform,
       _videoThumbnails = videoThumbnails,
       _thumbnails = thumbnails,
       _onOriginChecked = onOriginChecked,
       _onThumbnailDropped = onThumbnailDropped,
       _localDeviceId = localDeviceId,
       _deviceLabel = deviceLabel,
       _readsContentUris = readsContentUris ?? (() => HostPlatform.isAndroid),
       _isWeb = isWeb ?? (() => HostPlatform.isWeb),
       _findInLibrary = findInLibrary,
       _relinkPickerCopy = relinkPickerCopy,
       _volumes = volumeStatus ?? VolumeStatus(),
       _volumeProbeTtl = volumeProbeTtl,
       _clock = clock,
       _injectedMissingCheck = missingCheck,
       _openFile = openFile ?? _openAndClose,
       _orphanCheckWait = orphanCheckWait,
       _gate = gate ?? MediaFetchGate(maxConcurrent: kLocalResolveConcurrency),
       _thumbnailGate =
           thumbnailGate ??
           MediaFetchGate(
             maxConcurrent: kLocalThumbnailConcurrency,
             // Few, since every one still running holds an original in
             // memory: at most twice the cap is ever being made.
             maxDetached: kLocalThumbnailConcurrency,
             newestFirst: true,
           ),
       _originGate =
           originGate ??
           MediaFetchGate(
             maxConcurrent: kLocalOriginCheckConcurrency,
             // None: a check that overruns its slot keeps it. These are
             // background work, and letting overrunning ones carry on beside
             // new ones would put several times the cap on a slow share.
             maxDetached: 0,
           ),
       _usesSecurityScopedBookmarks =
           usesSecurityScopedBookmarks ??
           (() => HostPlatform.isIOS || HostPlatform.isMacOS);

  final VideoThumbnailService? _videoThumbnails;

  /// On-disk thumbnails of photo files, consulted before the original
  /// (issue #3337). Null leaves photo thumbnails as they were: the original,
  /// decoded small by the tile.
  final LocalThumbnailCache? _thumbnails;

  /// Told what [_checkOriginOnce] found. Serving a cached thumbnail skips
  /// the original, and scrolling past a photo whose file has gone used to be
  /// what flagged it; this is how that finding still reaches the row.
  final Future<void> Function(MediaItem item, VerifyResult verdict)?
  _onOriginChecked;

  /// Told when [_checkOriginOnce] drops a thumbnail made before its file
  /// changed. The next one is written to the same path, and the decoded
  /// image cache is keyed by path, so the old picture must leave memory too
  /// or it goes on being drawn for the new file.
  final Future<void> Function(MediaItem item)? _onThumbnailDropped;

  /// Rows whose original has been checked behind a cached thumbnail since
  /// this resolver was built. Once is enough: the point is to notice a file
  /// that went missing between sessions, not to stat on every scroll.
  final Set<String> _originChecked = {};

  /// Whether the volume under a path is mounted, memoized per mount root for
  /// [kVolumeProbeTtl].
  ///
  /// This resolver is a long-lived singleton and the highest-volume caller of
  /// the probe there is: one call per grid tile, and a 140 px grid puts 30-60
  /// tiles on screen on desktop. Un-memoized, a library on one unreachable
  /// share paid that share's stat timeout once per tile.
  ///
  /// A path on the system volume short-circuits inside the probe before any
  /// filesystem call, so an all-internal-disk library pays nothing.
  late final Future<bool> Function(String path) _volumeOnline = _volumes
      .newExpiringProbe(ttl: _volumeProbeTtl, clock: _clock);
  final VolumeStatus _volumes;
  final Duration _volumeProbeTtl;
  final DateTime Function()? _clock;

  /// Settles whether "no such file" means the file is gone (issue #5589).
  late final MissingFileCheck _missingCheck =
      _injectedMissingCheck ?? MissingFileCheck(volumeOnline: _volumeOnline);
  final MissingFileCheck? _injectedMissingCheck;

  /// Opens and closes the file at a path, throwing the system's own error.
  final Future<void> Function(String path) _openFile;

  final Duration _orphanCheckWait;

  static Future<void> _openAndClose(String path) async {
    final file = await File(path).open();
    await file.close();
  }

  /// Caps simultaneous resolutions and shares one in flight between rows
  /// pointing at the same file. Its own instance rather than the media
  /// store's: a dead mount must not consume the budget the gallery needs for
  /// store fetches.
  final MediaFetchGate _gate;

  /// Bounds the making of photo thumbnails and video posters from originals
  /// (issue #5587): [kLocalThumbnailConcurrency] at once, newest first, one
  /// per item, none holding its place past the slot budget, and a tile
  /// waiting past the total budget told it is still loading.
  ///
  /// Apart from [_gate]: that one bounds stats and opens, which are quick on
  /// any share that answers at all, while making a thumbnail reads the whole
  /// original. Sharing one budget would leave the quick work queued behind
  /// the slow.
  final MediaFetchGate _thumbnailGate;

  /// Bounds the background look at originals behind cached thumbnails; see
  /// [kLocalOriginCheckConcurrency].
  final MediaFetchGate _originGate;

  /// Whether this host resolves local files through security-scoped
  /// bookmarks (iOS / macOS) rather than a plain path.
  ///
  /// Injectable for the same reason [VolumeStatus.directoryExists] is: the
  /// unit shards run on Linux, so a hard `Platform.isMacOS` check would
  /// leave the bookmark branch — the only path that can resolve a sandboxed
  /// file, and the whole point of this resolver on Apple platforms —
  /// unexecuted in CI. Production always gets the real check.
  final bool Function() _usesSecurityScopedBookmarks;

  /// This device's sync id, for telling a file that is gone from one that
  /// was never here. Null when built without a source (direct construction
  /// in tests), in which case every row reads as this device's.
  final Future<String?> Function()? _localDeviceId;

  /// Names the device a row was linked on, for the "From {device}"
  /// placeholder. Consulted only on a foreign-origin miss.
  final Future<String?> Function(String deviceId)? _deviceLabel;

  /// Whether this host links files by content URI (Android). Injectable so
  /// the branch runs in the test shards, which run on Linux; production
  /// always gets the real check.
  final bool Function() _readsContentUris;

  /// A page has no file system: every local file row was linked on some
  /// other device, and nothing here is read (issue #4121).
  final bool Function() _isWeb;

  /// Searches the photo library for a file whose content URI stopped
  /// reading, by the metadata tiers (spec 6.3). Null when there is no
  /// library to search; answers null when the search finds nothing.
  final Future<MediaSourceData?> Function(MediaItem item)? _findInLibrary;

  /// Finds the photo a cleared Android picker cache copy came from and moves
  /// the row onto it (issue #5400), answering its bytes, or null when the
  /// library does not hold it. Null when there is no library to search.
  final Future<MediaSourceData?> Function(MediaItem item)? _relinkPickerCopy;

  /// [_localDeviceId]'s answer, memoized once it succeeds. A failed fetch
  /// (no database open yet) is not cached, so the next resolution asks again.
  String? _knownDeviceId;
  final _log = LoggerService.forClass(
    LocalFileResolver,
    category: LogCategory.media,
  );

  @override
  MediaSourceType get sourceType => MediaSourceType.localFile;

  @override
  bool canResolveOnThisDevice(MediaItem item) {
    // Device-local pointers don't cross machines, and every localFile row
    // records the device that imported it. This check is synchronous by
    // contract, so it can only consult an id a resolution has already
    // fetched; until then it stays optimistic and [resolve], which does
    // await the id, is the authority.
    final local = _knownDeviceId;
    final origin = item.originDeviceId;
    if (local == null || origin == null) return true;
    return origin == local;
  }

  /// The published name of [deviceId], or null when unknown or unset. Never
  /// throws: a label is decoration on a placeholder, not a verdict.
  Future<String?> _labelFor(String? deviceId) async {
    final lookup = _deviceLabel;
    if (deviceId == null || lookup == null) return null;
    try {
      return await lookup(deviceId);
    } catch (_) {
      return null;
    }
  }

  /// Whether [item]'s bytes were imported on a different device.
  ///
  /// Only consulted after a read has failed: a shared volume can make
  /// another device's path readable here, and a file that reads is a file,
  /// whoever imported it. Rows from before origin tracking carry no id and
  /// keep the plain verdict.
  Future<bool> _importedElsewhere(MediaItem item) async {
    final origin = item.originDeviceId;
    if (origin == null) return false;
    final local = await _thisDeviceId();
    return local != null && origin != local;
  }

  Future<String?> _thisDeviceId() async {
    if (_knownDeviceId != null) return _knownDeviceId;
    final source = _localDeviceId;
    if (source == null) return null;
    try {
      return _knownDeviceId = await source();
    } on Object catch (e) {
      // No database yet, or the metadata read failed: "unknown" is not
      // "elsewhere". The row keeps today's verdict rather than a guess.
      _log.debug('Local device id unavailable', error: e);
      return null;
    }
  }

  /// Coalescing key: rows are reference-linked, so the same photo attached to
  /// two dives is two rows pointing at one file. Sharing one in-flight
  /// resolution between them saves a stat per row on the same file.
  ///
  /// Keyed on BOTH pointers, not just the path. [_resolveInner] falls through
  /// from the path to the bookmark, so two rows with a common path but
  /// different bookmarks do not have the same answer -- keying on the path
  /// alone would hand the second row the first row's bytes whenever the path
  /// failed. Rows that share a key share every input that resolution reads.
  ///
  /// Falls back to the row id when neither pointer is set, so rows that
  /// cannot resolve anything never share one another's result. An Android
  /// picker cache copy adds the row id too: once the copy is gone, the
  /// library search reads the row itself (its name, date and dive), so two
  /// rows on one copy no longer have the same answer (issue #5400).
  static String _gateKey(MediaItem item) {
    final path = item.localPath ?? item.filePath ?? '';
    final ref = item.bookmarkRef ?? '';
    if (path.isEmpty && ref.isEmpty) return item.id;
    if (isPickerCacheCopy(path)) return '$path\u0000$ref\u0000${item.id}';
    // NUL separator: it cannot occur in a filesystem path or a keychain
    // ref, so no (path, ref) pair can collide with a different pair.
    return '$path\u0000$ref';
  }

  @override
  Future<MediaSourceData> resolve(MediaItem item) async {
    if (_isWeb()) {
      return UnavailableData(
        kind: UnavailableKind.fromOtherDevice,
        originDeviceLabel: await _labelFor(item.originDeviceId),
      );
    }
    final data = await _gate.run(_gateKey(item), () => _resolveInner(item));
    return _attributed(item, data);
  }

  /// [data], resolved for every row on [item]'s file, made [item]'s own.
  Future<MediaSourceData> _attributed(
    MediaItem item,
    MediaSourceData? data,
  ) async {
    // [MediaFetchGate]'s payload is nullable for the media store, where null
    // means "not in the store". _resolveInner is declared non-nullable and
    // always answers, so this fallback cannot be reached; it is written as a
    // total function rather than a `!` so a future change cannot turn a
    // resolver bug into a crash on a grid tile.
    final resolved =
        data ?? const UnavailableData(kind: UnavailableKind.notFound);
    // Outside the gate: rows sharing a file share the read, but each row
    // carries its own origin. A dead pointer on the device that imported the
    // file is a missing file; the same pointer anywhere else is a file this
    // device never had, and notFound is the one verdict that orphans a row
    // and syncs that claim back to the device that still has it.
    //
    // Whatever stopped this device reaching it: a path from another device
    // may as well be refused here as not be there (issue #5589).
    if (resolved is UnavailableData &&
        _neverHere.contains(resolved.kind) &&
        await _importedElsewhere(item)) {
      return UnavailableData(
        kind: UnavailableKind.fromOtherDevice,
        originDeviceLabel: await _labelFor(item.originDeviceId),
      );
    }
    return resolved;
  }

  static const _neverHere = {
    UnavailableKind.notFound,
    UnavailableKind.accessDenied,
    UnavailableKind.networkError,
  };

  /// [item]'s file, looked at as [look] says.
  ///
  /// Short of [_Look.read], a file that only a bookmark or content URI leads
  /// to carries no bytes, and is not to be drawn from.
  Future<MediaSourceData> _resolveInner(
    MediaItem item, {
    _Look look = _Look.read,
  }) async {
    final evidence = _Evidence();
    // Desktop path: localPath set, no bookmark needed.
    final localPath = item.localPath ?? item.filePath;
    if (localPath != null && localPath.isNotEmpty) {
      // Ask whether the volume is even mounted BEFORE touching the file
      // (#1182). The check used to sit after the exists() below, which meant
      // a library on a dead share paid a per-tile stat against that share --
      // each one parking a `dart:io` pool thread until the mount timed out --
      // and only then consulted a probe that could have answered for free.
      // Both databases run on this isolate with a synchronous
      // NativeDatabase, so starving that pool stalls SQLite too, which is how
      // a thumbnail problem became an app-wide freeze.
      //
      // Costs nothing for a path on the system volume: the probe resolves
      // those without a filesystem call at all.
      if (!await _volumeOnlineOrAssumed(localPath)) {
        return const UnavailableData(kind: UnavailableKind.volumeOffline);
      }
      final f = File(localPath);
      // Opened, not asked whether it exists: exists() answers false for any
      // error, a dropped connection included (issue #5589), and true for a
      // file the macOS sandbox lets this app stat and not open.
      final error = await _openError(localPath);
      if (error == null) {
        return FileData(file: f, servedFrom: ServedFrom.localDisk);
      }
      final failure = localFailureOf(error);
      // There, but it would not open: enough for a tile that is not going to
      // open it, and no finding about the file. Present but unopenable writes
      // nothing to the missing flag anywhere else (orphanFlagForVerdict), so
      // it is marked untouched here too.
      if (look == _Look.glance &&
          failure != LocalFailure.noSuchFile &&
          await f.exists()) {
        return FileData(
          file: f,
          originUntouched: true,
          servedFrom: ServedFrom.localDisk,
        );
      }
      _log.debug(
        'localPath did not open (${failure.name}), falling back to '
        'bookmark: "$localPath" [item ${item.id}]',
        error: error,
      );
      // The volume may have gone away since: a temporary condition, not a
      // dead pointer, and a bookmark read could mount it again.
      if (!await _volumeOnlineOrAssumed(localPath)) {
        return const UnavailableData(kind: UnavailableKind.volumeOffline);
      }
      evidence.path = (path: localPath, failure: failure);
    }

    final ref = item.bookmarkRef;
    if (ref == null || ref.isEmpty) {
      final recovered = await _recoverPickerCopy(item, localPath);
      if (recovered != null) return recovered;
      _log.warning(
        'No usable localPath and no bookmarkRef; item ${item.id} '
        'is unresolvable on this device',
      );
      return _conclude(evidence);
    }

    if (_readsContentUris()) {
      if (look == _Look.glance) return _unreadStandIn(localPath);
      try {
        if (look == _Look.check) {
          await _platform.checkUri(ref);
          return FileData(file: File(localPath ?? ''));
        }
        final bytes = await _platform.readUriBytes(ref);
        return BytesData(bytes: bytes, servedFrom: ServedFrom.localDisk);
      } on Object catch (e, st) {
        _log.warning(
          'Content URI failed for item ${item.id}',
          error: e,
          stackTrace: st,
        );
        evidence.uriFailure = localFailureOf(e);
        return _afterFailedUriRead(item, await _conclude(evidence));
      }
    }

    if (_usesSecurityScopedBookmarks()) {
      final blob = await _bookmarkStorage.read(ref);
      if (blob == null) {
        _log.warning(
          'Bookmark blob $ref missing from secure storage for '
          'item ${item.id}',
        );
        return _conclude(evidence);
      }
      if (look == _Look.glance) return _unreadStandIn(localPath);
      try {
        if (look == _Look.check) {
          await _platform.checkBookmark(blob);
          return FileData(file: File(localPath ?? ''));
        }
        // readBookmarkBytes is self-contained on the native side: it starts
        // security-scoped resource access, reads the file, and releases
        // access in a single call. Returning BytesData here (instead of
        // FileData from a resolved bookmark handle) avoids leaking the
        // security scope when callers forget to invoke releaseBookmark.
        final read = await _platform.readBookmarkBytes(blob);
        await storeRefreshedBookmark(
          _bookmarkStorage,
          ref,
          read.refreshedBookmark,
        );
        return BytesData(bytes: read.bytes, servedFrom: ServedFrom.localDisk);
      } catch (e, st) {
        _log.warning(
          'Bookmark failed for item ${item.id}',
          error: e,
          stackTrace: st,
        );
        // The file did not read, but a stale bookmark that resolved was
        // still re-minted: keep it, so the link outlives a later move.
        if (e is BookmarkReadFailure) {
          await storeRefreshedBookmark(
            _bookmarkStorage,
            ref,
            e.refreshedBookmark,
          );
        }
        evidence.bookmark = (
          failure: localFailureOf(e),
          place: bookmarkPlaceOf(e),
          again: () => _bookmarkFailure(blob),
        );
        return _conclude(evidence);
      }
    }

    return _conclude(evidence);
  }

  /// The photo a missing Android picker cache copy came from (issue #5400).
  ///
  /// Before #5400 the Files tab and Identify linked an Android pick by the
  /// copy file_picker makes in the app's cache, which the OS may clear. The
  /// photo itself is usually still in the library, so it is searched for
  /// once the copy is gone, and the row moved onto it. Only for this
  /// device's rows: another device's copy was never here.
  Future<MediaSourceData?> _recoverPickerCopy(
    MediaItem item,
    String? localPath,
  ) async {
    final relink = _relinkPickerCopy;
    if (relink == null || !_readsContentUris()) return null;
    if (localPath == null || !isPickerCacheCopy(localPath)) return null;
    if (await _importedElsewhere(item)) return null;
    try {
      return await relink(item);
    } on Object catch (e) {
      _log.warning('Library search for item ${item.id} failed', error: e);
      return null;
    }
  }

  /// A content URI that did not read, on this device (spec 6.3). Another
  /// device's URI never had a grant here, so it is left to [resolve]'s
  /// origin rule. Otherwise the library is searched by metadata before
  /// anything is decided: a re-indexed or moved photo is usually still
  /// there. What the search cannot recover keeps the [read]'s own answer: a
  /// lost grant is inconclusive, since the file may be exactly where it was.
  Future<MediaSourceData> _afterFailedUriRead(
    MediaItem item,
    UnavailableData read,
  ) async {
    if (await _importedElsewhere(item)) {
      return const UnavailableData(kind: UnavailableKind.notFound);
    }
    final search = _findInLibrary;
    if (search != null) {
      try {
        final found = await search(item);
        if (found != null) return found;
      } on Object catch (e) {
        _log.warning('Library search for item ${item.id} failed', error: e);
      }
    }
    return read;
  }

  /// [_volumeOnline], with a probe that itself failed treated as online.
  ///
  /// The probe is a filesystem call and can throw on the exact mounts it
  /// exists to classify. Reporting volumeOffline on a throw would be a guess;
  /// assuming online falls through to the file itself, which is what this
  /// resolver did before the probe was hoisted ahead of it, and lets the
  /// existing exists() / open() path produce the real answer.
  Future<bool> _volumeOnlineOrAssumed(String path) async {
    try {
      return await _volumeOnline(path);
    } on FileSystemException catch (e) {
      _log.debug('Volume probe failed for "$path"; assuming online', error: e);
      return true;
    }
  }

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => _thumbnail(item, target, checksOrigin: true);

  @override
  Future<MediaSourceData> resolveThumbnailUnchecked(
    MediaItem item, {
    required Size target,
  }) => _thumbnail(item, target, checksOrigin: false);

  Future<MediaSourceData> _thumbnail(
    MediaItem item,
    Size target, {
    required bool checksOrigin,
  }) async {
    // Nothing on a page is read, and nothing is cached there either.
    if (_isWeb()) return resolve(item);
    if (item.isVideo) {
      return _resolveVideoThumbnail(item, target, checksOrigin: checksOrigin);
    }
    final thumbnails = _thumbnails;
    if (thumbnails != null && item.mediaType == MediaType.photo) {
      return _resolvePhotoThumbnail(
        item,
        thumbnails,
        checksOrigin: checksOrigin,
      );
    }
    return resolve(item);
  }

  /// A video's tile: the poster frame made for one before, or one asked of
  /// the OS now (see [_resolveVideoPoster]), or else a stand-in for the
  /// movie-icon placeholder that reads none of the video (issue #5587).
  ///
  /// Posters are desktop-gated on purpose: native handlers exist only for
  /// macOS, Windows and Linux, so on mobile the channel call could only ever
  /// end in a MissingPluginException -> null. Locally-imported mobile media
  /// exits the poster path immediately anyway (iOS and Android both leave
  /// localPath null and key off a bookmark / content URI), but a row synced
  /// from a desktop device carries a localPath that means nothing here -
  /// without this gate that row would pay a stat, a cache lookup and a
  /// channel round-trip per render to reach the placeholder it was always
  /// going to show.
  Future<MediaSourceData> _resolveVideoThumbnail(
    MediaItem item,
    Size target, {
    required bool checksOrigin,
  }) async {
    final posters = _videoThumbnails;
    if (posters != null &&
        (HostPlatform.isMacOS ||
            HostPlatform.isWindows ||
            HostPlatform.isLinux)) {
      final poster = await _resolveVideoPoster(
        item,
        posters,
        target.longestSide.round().clamp(1, 4096),
        checksOrigin: checksOrigin,
      );
      if (poster != null) return poster;
    }
    return _videoStandIn(item);
  }

  /// The same decision tree as [verify], stopped before any byte read.
  ///
  /// [verify] answers by calling [resolve], which on the bookmark path hands
  /// back the file's whole contents: right for a sweep that must prove the
  /// bytes are reachable, ruinous for a report that asks about every row in
  /// the library. This gets as far as "is the pointer still there", which is
  /// what a diagnostic needs, using a stat and an open/close round-trip.
  ///
  /// Returns null for a row that only a read could settle, which is a row
  /// with no usable path and a bookmark: opening the security scope IS the
  /// read, so claiming the file is present on the strength of the bookmark
  /// existing would be a guess.
  @override
  Future<VerifyResult?> probe(MediaItem item) async {
    final evidence = _Evidence();
    final localPath = item.localPath ?? item.filePath;
    if (localPath != null && localPath.isNotEmpty) {
      if (!await _volumeOnlineOrAssumed(localPath)) {
        return VerifyResult.volumeOffline;
      }
      final error = await _openError(localPath);
      if (error == null) return VerifyResult.available;
      final failure = localFailureOf(error);
      // Present but unopenable (sandbox denial, revoked permission) is not a
      // dead pointer, exactly as in verify.
      if (failure != LocalFailure.noSuchFile &&
          await File(localPath).exists()) {
        return VerifyResult.transientError;
      }
      if (!await _volumeOnlineOrAssumed(localPath)) {
        return VerifyResult.volumeOffline;
      }
      evidence.path = (path: localPath, failure: failure);
    }
    final ref = item.bookmarkRef;
    if (ref != null && ref.isNotEmpty) return null;
    if (await _importedElsewhere(item)) return VerifyResult.fromOtherDevice;
    return _verdictFor(item, (await _conclude(evidence)).kind);
  }

  @override
  Future<VerifyResult> verify(MediaItem item) async {
    final data = await resolve(item);
    if (data is! UnavailableData) return VerifyResult.available;
    return _verdictFor(item, data.kind);
  }

  /// Releases the fetch gate's budget timers.
  ///
  /// Called from `localFileResolverProvider`'s `onDispose`. The resolver is a
  /// singleton per container, so without this a container that goes away with
  /// a tile still resolving leaves the gate's slot and caller budgets ticking
  /// against nobody. That is harmless in the app but fatal to a widget test,
  /// which fails teardown on any timer the tree left behind.
  void dispose() {
    _gate.dispose();
    _thumbnailGate.dispose();
    _originGate.dispose();
  }
}
