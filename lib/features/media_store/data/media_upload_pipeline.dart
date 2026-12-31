import 'dart:async';
import 'dart:io';

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/media_upload_quality_policy.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/data/image_compressor.dart';
import 'package:submersion/features/media_store/data/media_compressor.dart';
import 'package:submersion/features/media_store/data/thumbnail_generator.dart';
import 'package:submersion/features/media_store/data/video_transcoder.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/domain/media_backup_status.dart';
import 'package:submersion/features/media_store/domain/media_upload_quality.dart';

enum UploadOutcome {
  uploaded,
  deduplicated,
  skippedIneligible,

  /// Another store holds the row's copy and the library announces that one,
  /// so this device left the row alone (issue #3569).
  leftToAnotherStore,
  failed,
}

/// Retry delay for an item whose bytes could not be materialized. Chosen to
/// outlast the shortest asset-resolution lockout (24h) so each queue attempt
/// gets a genuine re-resolution rather than a cached refusal.
const Duration _sourceUnavailableRetryAfter = Duration(hours: 25);

/// The six-step upload pipeline (design spec section 9), photos and
/// single-shot transfers in Phase 1. Every step is idempotent: a crash
/// mid-item replays harmlessly because the content key derives from the
/// bytes and the head() dedup check short-circuits completed work.
class MediaUploadPipeline {
  MediaUploadPipeline({
    required MediaRepository mediaRepository,
    required MediaTransferQueueRepository queue,
    required MediaObjectStore store,
    required MediaSourceResolverRegistry registry,
    required MediaCacheStore cache,
    ThumbnailGenerator? thumbnails,
    MediaUploadQualityPolicy? quality,
    MediaCompressor? imageCompressor,
    VideoTranscoder? videoTranscoder,
    String? storeId,
    Future<bool> Function()? takesOver,
    Future<Set<String>> Function()? lightroomAccountIds,
    LibraryThumbnailRuleReader? libraryRule,
    DateTime Function()? now,
  }) : _mediaRepository = mediaRepository,
       _lightroomAccountIds = lightroomAccountIds,
       _libraryRule = libraryRule,
       _storeId = storeId,
       _takesOver = takesOver,
       _queue = queue,
       _store = store,
       _registry = registry,
       _cache = cache,
       _thumbnails =
           thumbnails ?? ThumbnailGenerator(registry: registry, cache: cache),
       _quality = quality ?? MediaUploadQualityPolicy(),
       _imageCompressor =
           imageCompressor ?? ImageCompressor(registry: registry, cache: cache),
       _videoTranscoder = videoTranscoder,
       _now = now ?? DateTime.now;

  final MediaRepository _mediaRepository;

  /// The store this pipeline uploads to (issue #3482): stamps made in
  /// another store do not skip an upload, and every stamp names this one.
  /// Null in tests that predate per-store stamps.
  final String? _storeId;

  /// Whether this pipeline's store is the one the library announces, asked
  /// per item since another device can move the library meanwhile. When it
  /// is not, rows stamped in another store are left alone (issue #3569).
  /// Null takes over, as before.
  final Future<bool> Function()? _takesOver;

  /// [_takesOver] asked now, before any work on an item. Every stamp asks
  /// again by passing [_takesOver] itself: staging, transcoding and the
  /// transfer can outlast another device moving the library (issue #3569),
  /// and the repository asks it inside the stamp's transaction, so the
  /// answer cannot go stale before the write.
  Future<bool> _takesOverNow() async => await _takesOver?.call() ?? true;
  final MediaTransferQueueRepository _queue;
  final MediaObjectStore _store;
  final MediaSourceResolverRegistry _registry;
  final MediaCacheStore _cache;
  final ThumbnailGenerator _thumbnails;
  final MediaUploadQualityPolicy _quality;
  final MediaCompressor _imageCompressor;
  final VideoTranscoder? _videoTranscoder;
  final DateTime Function() _now;
  final _log = LoggerService.forClass(
    MediaUploadPipeline,
    category: LogCategory.media,
  );

  /// Asked for a connector photo of some account, the one item whose
  /// answer depends on it: connector rows of other accounts are thumb-only.
  final Future<Set<String>> Function()? _lightroomAccountIds;

  /// Asked per item, so entries queued before a switch changed obey it as
  /// it is now (issue #5815). Null uploads every original.
  final LibraryThumbnailRuleReader? _libraryRule;

  /// Connector videos never download their original in v1 (Lightroom spec:
  /// match + thumbnail only), and Immich rows keep theirs on the server.
  /// The store carries just the thumb, derived from the rendition the
  /// resolver materializes (for Immich the preview, whose hash is the row's
  /// contentHash), and remoteUploadedAt stays null so a future playback
  /// phase can tell a poster frame from a playable original.
  Future<bool> _isThumbOnly(
    MediaItem item,
    LibraryThumbnailRule library,
  ) async => isThumbOnlyMedia(
    item,
    library: library,
    // A query over every account: skipped for the gallery photos, local
    // files and connector videos a backfill is mostly made of.
    lightroomAccountIds: thumbOnlyAsksAccounts(item)
        ? await _lightroomAccountIds?.call() ?? const {}
        : const {},
  );

  /// Abandons the provider-side sessions of resumable uploads whose queue
  /// rows were dropped (a re-upload override or a Transfers delete), so
  /// their parts do not wait a week for the verify sweep's reap (storage GC
  /// design, leak 4). Resumable sessions only exist for originals, so the
  /// key is the row's original key. Best-effort: a row without a hash, or a
  /// provider that refuses, is skipped.
  Future<void> abandonDroppedSessions(List<DroppedResume> dropped) async {
    for (final d in dropped) {
      try {
        final item = await _mediaRepository.getMediaById(d.mediaId);
        final hash = item?.contentHash;
        if (item == null || hash == null) continue;
        await _store.abandonResume(
          StoreKeys.objectKey(
            hash,
            extension: StoreKeys.extensionFor(item.originalFilename),
          ),
          d.resumeStateJson,
        );
      } on Exception catch (e) {
        _log.warning('Abandoning dropped session failed', error: e);
      }
    }
  }

  Future<UploadOutcome> process(MediaTransferQueueEntry entry) async {
    await _queue.markTransferring(entry.id);
    final found = await _mediaRepository.getMediaById(entry.mediaId);
    final elsewhere = found != null && stampedElsewhere(found, _storeId);
    final item = found == null ? null : stampsInStore(found, _storeId);
    if (item == null || !_isEligible(item)) {
      await _queue.markDone(entry.id);
      return UploadOutcome.skippedIneligible;
    }
    final isOverride = entry.overrideLevel != null;
    final library = await _libraryRule?.call() ?? LibraryThumbnailRule.off;
    final thumbOnly = await _isThumbOnly(item, library);
    // No level to choose for an item that sends only its thumbnail.
    if (!isOverride || thumbOnly) {
      final alreadyUploaded =
          item.remoteUploadedAt != null ||
          item.remoteCompressedUploadedAt != null;
      if (thumbOnly ? item.remoteThumbUploadedAt != null : alreadyUploaded) {
        await _queue.markDone(entry.id);
        return UploadOutcome.deduplicated;
      }
    }

    File? staged;
    CompressionResult? rendition;
    // Freshest resume state and its key, for terminal-failure session
    // abandonment (orphan-prevention spec 5.5): the queue row's copy can
    // lag when this very attempt created the session.
    var latestResumeJson = entry.resumeStateJson;
    String? resumableUploadKey;
    try {
      // Another store holds this row's copy and the library announces that
      // one, not ours: uploading here would erase its record and hand the row
      // back and forth with the device on it (issue #3569). Asked inside the
      // try: the answer is a database read, and a throw escaping process()
      // would strand the row in 'transferring' (issue #1270).
      if (elsewhere && !await _takesOverNow()) {
        return await _leaveToAnotherStore(entry, item, item.contentHash);
      }
      final source = await _registry.resolverFor(item.sourceType).resolve(item);
      if (source is UnavailableData &&
          source.kind == UnavailableKind.fromOtherDevice) {
        // The device that imported this file is the one that uploads it.
        // Nothing here can ever read the bytes, so the entry finishes now
        // rather than parking in Transfers as a failure that retries daily.
        await _queue.markDone(entry.id);
        return UploadOutcome.skippedIneligible;
      }
      staged = await _stage(source);
      if (staged == null) {
        // Resolution failure is rate-limited on a 24h/3d/7d clock of its own,
        // so retrying on the queue's minute-scale ladder would consume the
        // attempt budget without ever re-reaching the gallery.
        await _queue.markFailed(
          entry.id,
          'source unavailable on this device',
          retryAfter: _sourceUnavailableRetryAfter,
        );
        return UploadOutcome.failed;
      }

      final digest = await sha256OfFile(staged);
      // Only a missing thumbnail brings a covered item with a full copy here
      // (issue #5815). When the photo was edited since, that copy is the only
      // one of what it was and this record is all that names it, so the
      // record stays as it is.
      final recorded = item.contentHash ?? '';
      final changed = recorded.isNotEmpty && recorded != digest.hash;
      if (changed && library.covers(item) && hasFullCopyStamp(item)) {
        await _queue.markDone(entry.id);
        return UploadOutcome.deduplicated;
      }
      // Size can lag the hash: a row synced from another device arrives
      // with contentHash set but contentSizeBytes never stamped locally.
      if (item.contentHash != digest.hash ||
          item.contentSizeBytes != digest.sizeBytes) {
        await _mediaRepository.stampContentIdentity(
          item.id,
          contentHash: digest.hash,
          sizeBytes: digest.sizeBytes,
        );
      }

      // Thumb first (spec section 9 step 5): tiny, so remote devices get
      // something renderable while the original uploads. Best-effort - a
      // thumb failure must never block the original.
      // Set when a stamp is refused: another device took the row over for
      // the store the library announces while this upload ran, so nothing
      // more is written for it (issue #3569).
      var takenOver = false;
      // Best-effort only while the original follows. For a photo library
      // item that keeps only a thumbnail it is the whole upload, so calling
      // it done without one would leave the photo with no copy and no retry.
      String? thumbProblem;
      // A thumbnail is stored under the hash of the bytes it was made from, so
      // the one on record is no use to a photo edited since (issue #5815).
      if (item.remoteThumbUploadedAt == null || changed) {
        File? thumb;
        try {
          final resolver = _registry.resolverFor(item.sourceType);
          if (resolver case final HeldThumbnailsResolver held when changed) {
            held.forgetThumbnails(item);
          }
          thumb = await _thumbnails.generateFor(item);
          if (thumb != null) {
            final thumbKey = StoreKeys.thumbKey(digest.hash);
            if (await _store.head(thumbKey) == null) {
              await _store.putFile(thumbKey, thumb, contentType: 'image/jpeg');
            }
            takenOver = !await _mediaRepository.stampRemoteThumbUploaded(
              item.id,
              uploadedAt: _now(),
              storeId: _storeId,
              takesOver: _takesOver,
            );
          } else {
            thumbProblem = 'no thumbnail could be made on this device';
          }
        } on Exception catch (e) {
          thumbProblem = '$e';
          _log.warning('Thumb upload failed for ${item.id}: $e');
        } finally {
          if (thumb != null && await thumb.exists()) {
            await thumb.delete();
          }
        }
      }

      if (takenOver) {
        return await _leaveToAnotherStore(entry, item, digest.hash);
      }

      if (thumbOnly) {
        if (thumbProblem != null && library.covers(item)) {
          await _queue.markFailed(entry.id, thumbProblem);
          return UploadOutcome.failed;
        }
        await _queue.markDone(entry.id);
        return UploadOutcome.uploaded;
      }

      // Quality branch: a non-Original level uploads a compressed rendition
      // instead of the original. A null rendition (Original level, already
      // under the ceiling, undecodable, or a video with no transcoder in
      // Phase A) falls through to the untouched-original upload below.
      // An override entry forces its chosen level and replaces whatever the
      // store currently holds for this item.
      final hadOriginal = item.remoteUploadedAt != null;
      final hadCompressed = item.remoteCompressedUploadedAt != null;
      // A corrupt or future-enum override string must not fail the upload:
      // fall back to the library-wide configured level (MediaUploadQualityPolicy,
      // a synced setting -- not a per-device one) so the item still uploads.
      final level =
          (isOverride ? _tryParseQuality(entry.overrideLevel!) : null) ??
          await _quality.qualityFor(item.mediaType);
      rendition = await _renditionFor(item, staged, level, digest.hash);
      if (rendition != null) {
        final renditionKey = StoreKeys.renditionKey(
          digest.hash,
          ext: rendition.ext,
        );
        // Override forces a rewrite (the key ignores quality, so a level
        // change lands at the same key); otherwise head() dedups.
        final existingRendition = isOverride
            ? null
            : await _store.head(renditionKey);
        if (existingRendition == null) {
          await _store.putFile(
            renditionKey,
            rendition.file,
            contentType: StoreKeys.contentTypeFor(rendition.ext),
          );
        }
        final applied = await _mediaRepository.stampRemoteCompressedUploaded(
          item.id,
          uploadedAt: _now(),
          level: level.name,
          storeId: _storeId,
          takesOver: _takesOver,
          // First-writer-wins: on the dedup path the stored object was written
          // by the first uploader and may differ from this device's local
          // rendition (renditions are not hash-verified and can vary by level),
          // so record the authoritative stored size, not our local bytes. The
          // stored object's level is not recoverable, so it stays this device's
          // best signal (the design keeps one rendition per hash, not one per
          // level).
          sizeBytes: existingRendition?.sizeBytes ?? rendition.sizeBytes,
        );
        if (!applied) {
          if (item.mediaType != MediaType.video) {
            await _cleanupRendition(rendition.file);
          }
          return await _leaveToAnotherStore(entry, item, digest.hash);
        }
        if (item.mediaType != MediaType.video) {
          // Photos re-compress cheaply, so drop the temp rendition now.
          await _cleanupRendition(rendition.file);
        }
        // Namespace switch (override original -> compressed): drop the now
        // unreferenced original object.
        if (hadOriginal) {
          await _mediaRepository.clearRemoteUploaded(item.id);
          if (await _mediaRepository.countRowsWithOriginal(digest.hash) == 0) {
            await _bestEffortDelete(
              StoreKeys.objectKey(
                digest.hash,
                extension: StoreKeys.extensionFor(item.originalFilename),
              ),
              'abandoned original',
            );
          }
        }
        await _queue.markDone(entry.id);
        // Spec section 8: delete the deterministic transcode (and any stale
        // same-hash siblings from a level change) only AFTER markDone. It is
        // expensive to recreate, so removing it before the upload is committed
        // would force a re-transcode on retry if any step above threw. The
        // helper is best-effort and never throws.
        if (item.mediaType == MediaType.video) {
          await _cache.deleteTranscodeArtifacts(digest.hash);
        }
        return UploadOutcome.uploaded;
      }

      final extension = StoreKeys.extensionFor(item.originalFilename);
      final key = StoreKeys.objectKey(digest.hash, extension: extension);
      final existing = await _store.head(key);
      if (isOverride || existing == null) {
        // Resume state survives failures on the queue row; content
        // addressing makes replaying it against a re-materialized staging
        // copy safe (identical bytes, identical part boundaries).
        resumableUploadKey = key;
        await _store.putFile(
          key,
          staged,
          contentType: StoreKeys.contentTypeFor(extension),
          resumeStateJson: entry.resumeStateJson,
          onResumeStateChanged: (json) {
            latestResumeJson = json;
            unawaited(_queue.updateResumeState(entry.id, json));
          },
          onProgress: (sent, total) => unawaited(
            _queue.updateProgress(
              entry.id,
              transferredBytes: sent,
              totalBytes: total ?? digest.sizeBytes,
            ),
          ),
        );
      }

      if (!await _mediaRepository.stampRemoteUploaded(
        item.id,
        uploadedAt: _now(),
        storeId: _storeId,
        takesOver: _takesOver,
      )) {
        return await _leaveToAnotherStore(entry, item, digest.hash);
      }
      // Namespace switch (override compressed -> original): drop the now
      // unreferenced rendition object.
      if (hadCompressed) {
        await _mediaRepository.clearRemoteCompressed(item.id);
        if (await _mediaRepository.countRowsWithRendition(digest.hash) == 0) {
          await _bestEffortDelete(
            StoreKeys.renditionKey(
              digest.hash,
              ext: StoreKeys.renditionExtension(
                isVideo: item.mediaType == MediaType.video,
              ),
            ),
            'abandoned rendition',
          );
        }
      }
      await _queue.markDone(entry.id);
      // Transcode-once cleanup (spec section 8): a video that uploads its
      // original still clears any deterministic transcode left for this hash
      // (e.g. a prior attempt's rendition, then a switch to Original or a lost
      // engine) so it can't be stranded. Mirrors the rendition branch above;
      // best-effort and never throws.
      if (item.mediaType == MediaType.video) {
        await _cache.deleteTranscodeArtifacts(digest.hash);
      }
      return (isOverride || existing == null)
          ? UploadOutcome.uploaded
          : UploadOutcome.deduplicated;
    } on Object catch (e, stackTrace) {
      // Untyped on purpose (issue #1270). process() marks the row
      // 'transferring' before it does anything, and nextPending never selects
      // that state, so anything that escapes this catch leaves the row
      // invisible to the drainer - unretryable and unclearable from the
      // Transfers UI - until the next launch's reclaim pass hands it straight
      // back to whatever raised it. Errors are not hypothetical on this path:
      // an uninitialized singleton raises StateError (the same reasoning
      // MediaDeletionCoordinator._delete documents), and staging a large
      // original can raise OutOfMemoryError. Neither is an Exception, and
      // markFailed's backoff is a far better answer to both than a row that
      // wedges the queue head.
      _log.error(
        'Upload failed for media ${entry.mediaId}',
        error: e,
        stackTrace: stackTrace,
      );
      final terminal = await _queue.markFailed(entry.id, e.toString());
      // Terminal failure means the resume state will never be replayed:
      // abandon any provider-side session so its parts cannot strand
      // (orphan-prevention spec 5.5). retry() re-arms with the preserved
      // resume state; _validateResume then finds the session gone and
      // starts fresh - graceful either way.
      final abandonKey = resumableUploadKey;
      if (terminal && abandonKey != null && latestResumeJson != null) {
        try {
          await _store.abandonResume(abandonKey, latestResumeJson);
        } on Exception catch (abortError) {
          _log.warning(
            'Abandoning upload session failed for $abandonKey',
            error: abortError,
          );
        }
      }
      // Photos re-compress cheaply, so their rendition staging file is
      // discarded on failure (Phase A leaked it). Video renditions are
      // deterministic and PRESERVED for the retry (spec section 8).
      final failedRendition = rendition;
      if (failedRendition != null && item.mediaType != MediaType.video) {
        await _cleanupRendition(failedRendition.file);
      }
      return UploadOutcome.failed;
    } finally {
      // Best-effort cleanup of the staging temp file. Delete atomically and
      // tolerate a missing file rather than racing a separate exists() check:
      // the file may already be gone (a concurrent drain, a temp-dir teardown,
      // or OS reaping), and cleanup must never turn a successful upload into an
      // uncaught error.
      if (staged != null) {
        try {
          await staged.delete();
        } on PathNotFoundException {
          // Already removed -- nothing to clean up.
        }
      }
    }
  }

  /// Finishes [entry] for a row another store holds (issue #3569), with
  /// nothing more written for it. A video's transcode is kept for a retry
  /// that will not come now, so it goes too, as on the upload paths.
  Future<UploadOutcome> _leaveToAnotherStore(
    MediaTransferQueueEntry entry,
    MediaItem item,
    String? contentHash,
  ) async {
    await _queue.markDone(entry.id);
    if (item.mediaType == MediaType.video && contentHash != null) {
      await _cache.deleteTranscodeArtifacts(contentHash);
    }
    return UploadOutcome.leftToAnotherStore;
  }

  bool _isEligible(MediaItem item) {
    if (!kUploadableSources.contains(item.sourceType)) return false;
    if (item.mediaType == MediaType.instructorSignature) return false;
    final resolver = _registry.resolverFor(item.sourceType);
    return resolver.canResolveOnThisDevice(item);
  }

  /// Copies resolved bytes to a private temp file the pipeline owns, or null
  /// when there are none to copy.
  Future<File?> _stage(MediaSourceData data) async {
    switch (data) {
      case FileData(file: final f):
        final staged = await _cache.stagingFile();
        await f.copy(staged.path);
        return staged;
      case BytesData(bytes: final b):
        final staged = await _cache.stagingFile();
        await staged.writeAsBytes(b, flush: true);
        return staged;
      case NetworkData():
      case UnavailableData():
        return null;
    }
  }

  /// Chooses the compressor by media type; returns null for the Original
  /// level, when the compressor declines (ceiling/undecodable), or when a
  /// video has no transcoder registered (upload the original).
  Future<CompressionResult?> _renditionFor(
    MediaItem item,
    File source,
    MediaUploadQuality level,
    String contentHash,
  ) async {
    if (level == MediaUploadQuality.original) return null;
    if (item.mediaType == MediaType.video) {
      final transcoder = _videoTranscoder;
      if (transcoder == null) return null;
      final output = await _cache.transcodeFile(contentHash, level.name);
      if (await output.exists()) {
        // Transcode-once: a completed rendition survives retries and app
        // restarts; only markDone deletes it.
        return CompressionResult(
          file: output,
          ext: 'mp4',
          sizeBytes: await output.length(),
        );
      }
      return transcoder.transcode(item, source, level, output: output);
    }
    return _imageCompressor.compress(item, source, level);
  }

  Future<void> _cleanupRendition(File file) async {
    try {
      await file.delete();
    } on PathNotFoundException {
      // Already gone -- best-effort.
    }
  }

  /// Parses a persisted override level name, tolerating a corrupt or
  /// future-enum string (returns null so the caller can fall back) rather
  /// than throwing ArgumentError and failing the whole upload.
  MediaUploadQuality? _tryParseQuality(String name) {
    for (final quality in MediaUploadQuality.values) {
      if (quality.name == name) return quality;
    }
    _log.warning('Ignoring unrecognized override upload level "$name"');
    return null;
  }

  /// Deletes a now-unreferenced store object as best-effort cleanup after a
  /// namespace switch. The primary upload has already succeeded, so a
  /// transient/auth failure here must not turn the outcome into a failure
  /// (which would endlessly retry an upload whose bytes are already stored).
  Future<void> _bestEffortDelete(String key, String label) async {
    try {
      await _store.delete(key);
    } on Exception catch (e, stackTrace) {
      _log.warning(
        'Best-effort cleanup of $label object failed for $key '
        '(upload already succeeded)',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }
}
