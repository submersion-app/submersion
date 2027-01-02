import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/gallery_asset_reader.dart';
import 'package:submersion/features/media/data/services/gallery_disk_thumbnails.dart';
import 'package:submersion/features/media/data/services/gallery_thumbnail_cache.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';

/// Resolves [MediaSourceType.platformGallery] items via [photo_manager].
///
/// Gallery photos are universally addressable on the device that owns the
/// platform library, but on a synced second device the [platformAssetId]
/// stored in the database is device-specific and will not load directly.
/// This resolver delegates to [AssetResolutionService] for a 3-step fallback:
///   1. Check [LocalAssetCacheRepository] for a previously resolved local ID.
///   2. Try [platformAssetId] directly (works on the originating device).
///   3. Search the gallery by filename + timestamp, then timestamp + dimensions.
class PlatformGalleryResolver
    implements
        MediaSourceResolver,
        TileThumbnailResolver,
        UncheckedThumbnailResolver,
        HeldThumbnailsResolver {
  final AssetResolutionService _resolutionService;

  /// Memoizes thumbnail bytes across tile recycling and caps concurrent
  /// PhotoKit traffic. Must be shared process-wide to be worth anything -- a
  /// per-resolver instance would be discarded on every provider rebuild -- so
  /// production injects the singleton from [galleryThumbnailCacheProvider].
  final GalleryThumbnailCache _thumbnailCache;

  /// False on Windows and Linux, which have no photo library for
  /// photo_manager to read (it has no backend there). Every gallery row on
  /// such a device was linked on another one, so this resolver answers
  /// [UnavailableKind.fromOtherDevice] for all of them without consulting
  /// [AssetResolutionService], whose gallery search is an interactive file
  /// dialog on those platforms.
  ///
  /// [UnavailableKind.notFound] is the one verdict that orphans a row, and
  /// the write syncs, so it is origin-qualified. A host without a library
  /// never gives it for a row that carries an asset id: a Linux device would
  /// otherwise mark photos still safe in a Mac's or phone's library missing
  /// everywhere. A host with a library gives it only when the search fails
  /// for a row whose origin is this device ([_linkedHere], via [_missing]);
  /// a row linked elsewhere, or with no origin yet, is
  /// [UnavailableKind.fromOtherDevice]. A row with no asset id at all has
  /// nothing to search for and is notFound on every host.
  final bool _hasPhotoLibrary;

  /// Names the device a row was linked on, for the "From {device}"
  /// placeholder. Consulted only when this host has no photo library.
  final Future<String?> Function(String deviceId)? _deviceLabel;

  Future<UnavailableData> _elsewhereFor(MediaItem item) async =>
      UnavailableData(
        kind: UnavailableKind.fromOtherDevice,
        originDeviceLabel: await _labelFor(item.originDeviceId),
      );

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

  /// [assetReader] performs the byte reads and existence checks once an id
  /// is resolved. Production uses photo_manager; tests inject a fake library.
  ///
  /// [localDeviceId] names this device, so a miss can be judged by where the
  /// row was linked. Fetched lazily, only when a search fails, and memoized
  /// once it succeeds.
  PlatformGalleryResolver({
    required AssetResolutionService resolutionService,
    GalleryThumbnailCache? thumbnailCache,
    bool hasPhotoLibrary = true,
    GalleryAssetReader? assetReader,
    Future<String?> Function(String deviceId)? deviceLabel,
    Future<String?> Function()? localDeviceId,
    GalleryDiskThumbnails? diskThumbnails,
    Future<void> Function(MediaItem item, VerifyResult verdict)?
    onOriginChecked,
    Future<void> Function(MediaItem item)? onThumbnailDropped,
    Future<bool> Function(MediaItem item)? excusesMissing,
    Duration checkTimeout = const Duration(seconds: 30),
  }) : _resolutionService = resolutionService,
       _thumbnailCache = thumbnailCache ?? GalleryThumbnailCache(),
       _hasPhotoLibrary = hasPhotoLibrary,
       _reader = assetReader ?? const PhotoManagerAssetReader(),
       _deviceLabel = deviceLabel,
       _localDeviceId = localDeviceId,
       _diskThumbnails = diskThumbnails,
       _onOriginChecked = onOriginChecked,
       _onThumbnailDropped = onThumbnailDropped,
       _excusesMissing = excusesMissing,
       _checkTimeout = checkTimeout;

  /// How long a row's check may take before it is given up. The checks run
  /// one at a time, so one that never answers would hold up every later
  /// check of the session.
  final Duration _checkTimeout;

  /// Disk misses being fetched and written, by disk key, so a tile asking
  /// for a copy another is writing waits for it instead of asking Photos
  /// again.
  final Map<String, Future<MediaSourceData>> _misses = {};

  /// Copies of grid tiles' thumbnails on disk (issue #5332). Null leaves a
  /// tile asking the library every time, as before.
  final GalleryDiskThumbnails? _diskThumbnails;

  /// Told what [_checkRow] found behind a copy. Serving a copy skips the
  /// library, so the tile no longer learns whether the photo is still
  /// there; this writes it down instead.
  final Future<void> Function(MediaItem item, VerifyResult verdict)?
  _onOriginChecked;

  /// Told when [_checkCopy] or [_servable] drops a copy, so its decoded
  /// image leaves memory with it.
  final Future<void> Function(MediaItem item)? _onThumbnailDropped;

  /// Whether an original gone from this device's library is no loss: only
  /// its thumbnail was to be kept, and the store has it (issue #5815).
  final Future<bool> Function(MediaItem item)? _excusesMissing;

  /// What [_checkRow] found for each row this session, by [_rowKey]: the
  /// check runs once per row, and every copy of the row is held to it.
  final Map<String, Future<_RowCheck>> _rowChecks = {};

  /// [_rowChecks] that have finished, so a copy can be held to one before
  /// it is served.
  final Map<String, _RowCheck> _rowResults = {};

  /// The copies, by disk key, that have been checked or written this
  /// session.
  final Set<String> _checkedCopies = {};

  /// Whether the last copy written reached the disk. While copies are
  /// written, a disk miss reads the library afresh (see
  /// [resolveTileThumbnail]); while they cannot be, the byte cache is all a
  /// returning tile has, and what it holds is served but not written.
  bool _copiesWritten = true;

  /// The checks behind copies, one at a time: each is a few photo library
  /// requests, and a scroll serves hundreds of copies.
  Future<void> _originCheckQueue = Future<void>.value();

  /// Completes once every check queued so far has run.
  @visibleForTesting
  Future<void> get originChecks => _originCheckQueue;

  final GalleryAssetReader _reader;
  final Future<String?> Function()? _localDeviceId;

  /// [_localDeviceId]'s answer, memoized once it succeeds. A failed fetch is
  /// not cached, so the next miss asks again.
  String? _knownDeviceId;
  final _log = LoggerService.forClass(
    PlatformGalleryResolver,
    category: LogCategory.media,
  );

  Future<String?> _thisDeviceId() async {
    if (_knownDeviceId != null) return _knownDeviceId;
    final source = _localDeviceId;
    if (source == null) return null;
    try {
      return _knownDeviceId = await source();
    } on Object catch (e) {
      // "Unknown" is not "linked here": a miss then says nothing about the
      // bytes, which is the safe answer when the answer syncs.
      _log.debug('Local device id unavailable', error: e);
      return null;
    }
  }

  /// Whether [item] was provably linked on this device.
  ///
  /// Only then is a failed search evidence the photo is gone. A row linked
  /// elsewhere is one this device never had; a row with no origin was linked
  /// before gallery rows recorded one, and until the gallery origin backfill
  /// stamps it no device can prove it is the one (media sync program spec
  /// 6.1). Either way the verdict must not orphan a row on every device.
  Future<bool> _linkedHere(MediaItem item) async {
    final origin = item.originDeviceId;
    if (origin == null) return false;
    final local = await _thisDeviceId();
    return local != null && origin == local;
  }

  /// The verdict for a gallery search that came back empty.
  Future<VerifyResult> _missVerdict(MediaItem item) async {
    if (!await _linkedHere(item)) return VerifyResult.fromOtherDevice;
    return await _excusesMissing?.call(item) ?? false
        ? VerifyResult.keptAsThumbnail
        : VerifyResult.notFound;
  }

  /// [_missVerdict] for a request that wanted the bytes.
  Future<UnavailableData> _missing(MediaItem item) async =>
      switch (await _missVerdict(item)) {
        VerifyResult.keptAsThumbnail => const UnavailableData(
          kind: UnavailableKind.keptAsThumbnail,
        ),
        VerifyResult.notFound => const UnavailableData(
          kind: UnavailableKind.notFound,
        ),
        _ => await _elsewhereFor(item),
      };

  @override
  MediaSourceType get sourceType => MediaSourceType.platformGallery;

  @override
  bool canResolveOnThisDevice(MediaItem item) => _hasPhotoLibrary;

  @override
  Future<MediaSourceData> resolve(MediaItem item) async {
    final assetId = item.platformAssetId;
    if (assetId == null || assetId.isEmpty) {
      return const UnavailableData(kind: UnavailableKind.notFound);
    }
    if (!_hasPhotoLibrary) return _elsewhereFor(item);
    final resolution = await _resolutionService.resolveAssetId(item);
    // Checked before the id, because accessDenied always carries a null id
    // and collapsing the two would report "your photo is gone" for what is
    // really "let me look at your photos".
    if (resolution.status == ResolutionStatus.accessDenied) {
      return UnavailableData(
        kind: UnavailableKind.accessDenied,
        limitedAccess: resolution.limitedAccess,
      );
    }
    final resolvedId = resolution.localAssetId;
    if (resolvedId == null) return _missing(item);
    final original = await _original(resolvedId);
    if (original != null) return original;
    // A cached mapping is trusted without re-proving it, so the photo can
    // stop reading under it: dropped from a limited selection, or
    // re-indexed. Search again before calling it gone (spec 6.3), and keep
    // an inconclusive answer, which would otherwise read as notFound here.
    final again = await _resolutionService.reresolve(item);
    if (again.status == ResolutionStatus.accessDenied) {
      return UnavailableData(
        kind: UnavailableKind.accessDenied,
        limitedAccess: again.limitedAccess,
      );
    }
    final newId = again.localAssetId;
    if (newId != null && newId != resolvedId) {
      final found = await _original(newId);
      if (found != null) return found;
    }
    return _missing(item);
  }

  /// Asset [id]'s original, as [readGalleryOriginal] reads it.
  ///
  /// The file wherever there is one (issues #4699, #4999): read as bytes,
  /// the original sat whole in memory, a 4K video's hundreds of MB to stage
  /// one upload, and a copy for every viewer page on top of its decoded
  /// bitmap.
  Future<MediaSourceData?> _original(String id) =>
      readGalleryOriginal(_reader, id);

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) async {
    final assetId = item.platformAssetId;
    if (assetId == null || assetId.isEmpty) {
      return const UnavailableData(kind: UnavailableKind.notFound);
    }
    if (!_hasPhotoLibrary) return _elsewhereFor(item);
    final width = target.width.toInt();
    final height = target.height.toInt();
    // Keyed by size as well as item: the grid and the viewer ask for different
    // targets and must not serve each other's bytes.
    final bytes = await _thumbnailCache.getOrFetch(
      _bytesKey(item, width, height),
      () => _fetchThumbnail(item, width, height),
    );
    if (bytes == null) {
      // _fetchThumbnail returns Uint8List? and has already discarded WHY, so
      // re-derive it. Failure path only, and getOrFetch never caches a null
      // (gallery_thumbnail_cache.dart:99-103), so this costs nothing in the
      // common case. resolveAssetId short-circuits at the permission check
      // before it queries the gallery.
      //
      // Load-bearing: grid tiles call resolveThumbnail, so without this every
      // tile on a permission-revoked device reports notFound and the
      // reconciler would orphan the whole library.
      final again = await _resolutionService.resolveAssetId(item);
      if (again.status == ResolutionStatus.accessDenied) {
        return UnavailableData(
          kind: UnavailableKind.accessDenied,
          limitedAccess: again.limitedAccess,
        );
      }
      return _missing(item);
    }
    return BytesData(
      bytes: bytes,
      servedFrom: ServedFrom.platformGallery,
      servedTier: ServedTier.thumbnail,
    );
  }

  /// The byte cache's key for [item] at [width] x [height]: every key of
  /// [item]'s starts with [_bytesKeyPrefix].
  static String _bytesKey(MediaItem item, int width, int height) =>
      '${_bytesKeyPrefix(item)}${width}x$height';

  /// The asset id is part of it, so a row relinked to another photo does
  /// not find the old one's bytes.
  static String _bytesKeyPrefix(MediaItem item) => '${_rowKey(item)}@';

  /// A row and the photo it points at, which is what a check is about.
  static String _rowKey(MediaItem item) =>
      '${item.id}\u0000${item.platformAssetId ?? ''}';

  /// [resolveThumbnail], with the answer kept on disk and served from there
  /// next time (issue #5332).
  ///
  /// A copy is served without asking the library, so a tile scrolled back
  /// into view, or shown after a restart, is a file read and paints on its
  /// first frame. What the library would have proved is checked once per
  /// row and session behind it, and every copy is held to that check
  /// ([_checkCopy]): once it is in, a copy of a photo gone or edited since
  /// is not served at all. An orphaned row skips the copies: its photo
  /// decides whether the flag clears.
  @override
  Future<MediaSourceData> resolveTileThumbnail(
    MediaItem item, {
    required Size target,
  }) => _tileThumbnail(item, target, checksOrigin: true);

  @override
  Future<MediaSourceData> resolveThumbnailUnchecked(
    MediaItem item, {
    required Size target,
  }) => _tileThumbnail(item, target, checksOrigin: false);

  Future<MediaSourceData> _tileThumbnail(
    MediaItem item,
    Size target, {
    required bool checksOrigin,
  }) async {
    final disk = _diskThumbnails;
    final assetId = item.platformAssetId;
    if (disk == null ||
        !_hasPhotoLibrary ||
        assetId == null ||
        assetId.isEmpty) {
      return resolveThumbnail(item, target: target);
    }
    final width = target.width.toInt();
    final height = target.height.toInt();
    final key = GalleryDiskThumbnails.keyFor(item, width, height);
    if (!item.isOrphaned) {
      final copy = await disk.cached(item, width, height);
      if (copy != null && await _servable(item, copy, width, height)) {
        if (checksOrigin && _checkedCopies.add(key)) {
          _originCheckQueue = _originCheckQueue.then(
            (_) => _checkCopy(item, copy, width, height),
          );
        }
        return FileData(
          file: copy,
          isPoster: item.isVideo,
          originUntouched: true,
          servedFrom: ServedFrom.platformGallery,
          servedTier: ServedTier.thumbnail,
        );
      }
    }
    final inFlight = _misses[key];
    if (inFlight != null) return inFlight;
    final miss = _fetchAndKeep(item, target, disk, key);
    _misses[key] = miss;
    try {
      return await miss;
    } finally {
      if (identical(_misses[key], miss)) _misses.remove(key);
    }
  }

  /// A disk miss: [item]'s thumbnail from the library, kept as its copy
  /// under [key].
  ///
  /// A copy is written only from what the library hands over now. Bytes
  /// held in memory, or coming from a fetch that started earlier, may
  /// predate an edit, and written out they would carry a new time and pass
  /// every later check. While copies are written, held bytes are let go and
  /// read again; bytes not read now are served as they are and not written.
  ///
  /// Never throws: a read that fails is [UnavailableKind.stillFetching],
  /// which a tile offers to retry and which is never taken as the photo
  /// being gone.
  Future<MediaSourceData> _fetchAndKeep(
    MediaItem item,
    Size target,
    GalleryDiskThumbnails disk,
    String key,
  ) async {
    final width = target.width.toInt();
    final height = target.height.toInt();
    final bytesKey = _bytesKey(item, width, height);
    var held = _thumbnailCache.containsKey(bytesKey);
    if (held && _copiesWritten) {
      _thumbnailCache.invalidate(bytesKey);
      held = false;
    }
    final joined = _thumbnailCache.isFetching(bytesKey);
    final MediaSourceData fetched;
    try {
      fetched = await resolveThumbnail(item, target: target);
    } on Object catch (e) {
      _log.debug('Photo library read failed for ${item.id}', error: e);
      return const UnavailableData(kind: UnavailableKind.stillFetching);
    }
    if (fetched is! BytesData || held || joined) return fetched;
    // The library just answered for this photo, whatever a check found
    // earlier: its copy is served again from here on.
    final rowKey = _rowKey(item);
    if (_rowResults[rowKey]?.available == false) {
      _rowResults.remove(rowKey);
      _rowChecks.remove(rowKey);
    }
    // Nothing to keep, and no sign the disk cannot keep anything.
    if (fetched.bytes.isEmpty) return fetched;
    final copy = await disk.put(item, width, height, fetched.bytes);
    _copiesWritten = copy != null;
    if (copy == null) return fetched;
    _checkedCopies.add(key);
    return FileData(
      file: copy,
      isPoster: item.isVideo,
      servedFrom: ServedFrom.platformGallery,
      servedTier: ServedTier.thumbnail,
    );
  }

  /// Whether [copy] may be served by what this session already knows of
  /// its row. A copy the finished check finds stale is removed here, so
  /// the library is asked instead.
  Future<bool> _servable(
    MediaItem item,
    File copy,
    int width,
    int height,
  ) async {
    final row = _rowResults[_rowKey(item)];
    if (row == null) return true;
    if (!row.available) return false;
    if (!await _olderThan(copy, row.modified)) return true;
    await _dropCopy(item, width, height);
    return false;
  }

  /// Holds [copy] to its row's check, off the tile's path.
  ///
  /// The check runs once per row ([_checkRow]). A photo gone or out of
  /// reach loses every copy; one edited since [copy] was made loses this
  /// one, and the next request reads the library again.
  Future<void> _checkCopy(
    MediaItem item,
    File copy,
    int width,
    int height,
  ) async {
    final rowKey = _rowKey(item);
    final pending = _rowChecks[rowKey] ??= _checkRow(item);
    try {
      final row = await pending.timeout(_checkTimeout);
      _rowResults[rowKey] = row;
      if (!row.available) {
        await _diskThumbnails?.remove(item);
        forgetThumbnails(item);
        await _tellDropped(item);
      } else if (await _olderThan(copy, row.modified)) {
        await _dropCopy(item, width, height);
      }
    } on Object catch (e) {
      // A check that failed is asked again for the row's next copy, rather
      // than leaving every copy of the row unchecked for the session.
      if (identical(_rowChecks[rowKey], pending)) _rowChecks.remove(rowKey);
      // And this copy is checked again the next time it is shown.
      _checkedCopies.remove(GalleryDiskThumbnails.keyFor(item, width, height));
      _log.debug('Photo check failed for item ${item.id}', error: e);
    }
  }

  /// Asks the library about [item]'s photo: whether it is there, writing
  /// down the verdict as a tile's own resolution would have, and when it
  /// last changed.
  Future<_RowCheck> _checkRow(MediaItem item) async {
    final verdict = await verify(item);
    try {
      await _onOriginChecked?.call(item, verdict);
    } on Object catch (e) {
      // A verdict not written down still says whether to keep the copies.
      _log.debug('Could not record the photo check of ${item.id}', error: e);
    }
    if (verdict != VerifyResult.available) {
      return const (available: false, modified: null);
    }
    final id = await _resolveId(item);
    return (
      available: true,
      modified: id == null ? null : await _reader.modifiedAt(id),
    );
  }

  /// Removes [item]'s copy at [width] x [height] and its bytes.
  Future<void> _dropCopy(MediaItem item, int width, int height) async {
    await _diskThumbnails?.removeCopy(item, width, height);
    _thumbnailCache.invalidate(_bytesKey(item, width, height));
    await _tellDropped(item);
  }

  @override
  void forgetThumbnails(MediaItem item) {
    final prefix = _bytesKeyPrefix(item);
    _thumbnailCache.invalidateWhere((key) => key.startsWith(prefix));
  }

  /// [_onThumbnailDropped], which runs on a tile's path from [_servable]
  /// and so must not turn a failure of its own into a broken tile.
  Future<void> _tellDropped(MediaItem item) async {
    try {
      await _onThumbnailDropped?.call(item);
    } on Object catch (e) {
      _log.debug('Could not let go of the images of ${item.id}', error: e);
    }
  }

  /// How finely [GalleryAssetReader.modifiedAt] is reported: photo_manager
  /// gives whole seconds.
  static const Duration _modifiedPrecision = Duration(seconds: 1);

  /// Whether [copy] may have been written before the change [modified]
  /// reports. The time comes in whole seconds, so a copy made within the
  /// second it names may predate the change, and counts as older.
  static Future<bool> _olderThan(File copy, DateTime? modified) async {
    if (modified == null) return false;
    try {
      return (await copy.lastModified()).isBefore(
        modified.add(_modifiedPrecision),
      );
    } on FileSystemException {
      return false;
    }
  }

  /// Runs only on a cache miss.
  Future<Uint8List?> _fetchThumbnail(
    MediaItem item,
    int width,
    int height,
  ) async {
    final resolvedId = await _resolveId(item);
    if (resolvedId == null) return null;
    final bytes = await _thumbBytes(resolvedId, width, height);
    if (bytes != null) return bytes;
    // The mapping produced no bytes. That is now the ONLY staleness signal:
    // resolveAssetId no longer pre-checks with a throwaway fetch. Drop the
    // mapping, search the gallery again, and retry once against a genuinely
    // different id.
    final retry = await _resolutionService.reresolve(item);
    final retryId = retry.localAssetId;
    if (retryId == null || retryId == resolvedId) return null;
    return _thumbBytes(retryId, width, height);
  }

  Future<Uint8List?> _thumbBytes(String id, int width, int height) =>
      _reader.thumbnailBytes(id, width, height);

  @override
  Future<VerifyResult> verify(MediaItem item) async {
    final assetId = item.platformAssetId;
    if (assetId == null || assetId.isEmpty) return VerifyResult.notFound;
    if (!_hasPhotoLibrary) return VerifyResult.fromOtherDevice;
    final resolution = await _resolutionService.resolveAssetId(item);
    // Before the id check: accessDenied always carries a null id, and
    // returning notFound here is what used to let a revoked permission mark
    // every row in the library orphaned.
    if (resolution.status == ResolutionStatus.accessDenied) {
      return VerifyResult.accessDenied;
    }
    final resolvedId = resolution.localAssetId;
    if (resolvedId != null && await _reader.exists(resolvedId)) {
      return VerifyResult.available;
    }
    // A cached mapping whose asset no longer exists is searched again, as
    // in resolve: an inconclusive search must not become the orphaning
    // verdict (spec 6.3).
    if (resolvedId != null) {
      final again = await _resolutionService.reresolve(item);
      if (again.status == ResolutionStatus.accessDenied) {
        return VerifyResult.accessDenied;
      }
      final newId = again.localAssetId;
      if (newId != null && newId != resolvedId && await _reader.exists(newId)) {
        return VerifyResult.available;
      }
    }
    return _missVerdict(item);
  }

  /// Delegates to [AssetResolutionService] to obtain the local asset ID.
  /// Returns null when resolution fails or no match is found.
  Future<String?> _resolveId(MediaItem item) async {
    final result = await _resolutionService.resolveAssetId(item);
    if (result.status == ResolutionStatus.unavailable ||
        result.localAssetId == null) {
      return null;
    }
    return result.localAssetId;
  }
}

/// What a check found about a row's photo: whether the library has it, and
/// when it last changed, if known.
typedef _RowCheck = ({bool available, DateTime? modified});
