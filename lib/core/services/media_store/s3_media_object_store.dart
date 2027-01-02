import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/s3/s3_api_client.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/media_streaming.dart';
import 'package:submersion/core/services/media_store/resumable_download.dart';

/// S3-backed media object store.
///
/// Wire keys are '$keyPrefix$key' -- S3ApiClient._target does NOT apply the
/// configured prefix, so this adapter must. Objects at or below
/// [partSizeBytes] use single-shot transfers; larger objects go through S3
/// multipart with per-part resume state (design spec section 8.2), and
/// downloads above [downloadChunkBytes] stream Range chunks to disk so
/// memory stays bounded for arbitrarily large media.
class S3MediaObjectStore
    implements
        MediaObjectStore,
        DirectLinkStore,
        NamedLinkStore,
        ResumableDownloadStore {
  S3MediaObjectStore({
    required S3ApiClient client,
    required String keyPrefix,
    this.partSizeBytes = 8 * 1024 * 1024,
    this.downloadChunkBytes = 8 * 1024 * 1024,
    DateTime Function()? now,
  }) : _client = client,
       _keyPrefix = keyPrefix,
       _now = now ?? DateTime.now;

  final S3ApiClient _client;
  final String _keyPrefix;

  /// Multipart part size, and the single-shot/multipart threshold.
  final int partSizeBytes;

  /// Range-GET chunk size, and the whole-body/chunked download threshold.
  final int downloadChunkBytes;

  final DateTime Function() _now;

  static const _log = LoggerService(
    'S3MediaObjectStore',
    category: LogCategory.media,
  );

  String _wire(String key) => '$_keyPrefix$key';

  /// A presigned link a browser's video player streams from (issue
  /// #4162). Signed locally: no request reaches the store, and every link
  /// is new, so [fresh] changes nothing.
  @override
  Future<DirectLink> directLink(String key, {bool fresh = false}) async {
    final issuedAt = _now();
    final url = _client.presignGet(_wire(key), expiresIn: kS3PresignLifetime);
    // A link that will not play gives the player only a bare error (a wrong
    // region, a clock far off), so say where it was signed for. Never the
    // signature or the key id.
    final scope = url.queryParameters['X-Amz-Credential']?.split('/');
    _log.info(
      'Video link for ${url.scheme}://${url.host}${url.hasPort ? ':${url.port}' : ''}'
      '${url.path} signed for region '
      '${scope != null && scope.length > 2 ? scope[2] : 'unknown'}',
    );
    return DirectLink(url: url, expiresAt: issuedAt.add(kS3PresignLifetime));
  }

  /// A presigned link that saves the object as [fileName] (issue #4169).
  @override
  Future<Uri> namedLink(String key, {required String fileName}) async =>
      _client.presignGet(
        _wire(key),
        expiresIn: kS3PresignLifetime,
        downloadName: fileName,
      );

  @override
  Future<StoreObjectInfo?> head(String key) async {
    try {
      final info = await _client.headObject(_wire(key));
      if (info == null) return null;
      return StoreObjectInfo(
        key: key,
        sizeBytes: info.size,
        lastModified: info.lastModified,
      );
    } on CloudStorageException catch (e) {
      throw _map('head', key, e);
    }
  }

  @override
  Future<void> putFile(
    String key,
    File source, {
    required String contentType,
    TransferProgressCallback? onProgress,
    String? resumeStateJson,
    void Function(String resumeStateJson)? onResumeStateChanged,
  }) async {
    final int length;
    try {
      length = await source.length();
    } on FileSystemException catch (e) {
      throw MediaStoreException(
        'cannot read source for $key',
        kind: MediaStoreErrorKind.fatal,
        cause: e,
      );
    }
    if (length <= partSizeBytes) {
      final Uint8List bytes;
      try {
        bytes = await source.readAsBytes();
      } on FileSystemException catch (e) {
        throw MediaStoreException(
          'cannot read source for $key',
          kind: MediaStoreErrorKind.fatal,
          cause: e,
        );
      }
      try {
        await _client.putObject(_wire(key), bytes, contentType: contentType);
        onProgress?.call(bytes.length, bytes.length);
      } on CloudStorageException catch (e) {
        throw _map('put', key, e);
      }
      return;
    }
    await _putMultipart(
      key,
      source,
      length,
      contentType: contentType,
      onProgress: onProgress,
      resumeStateJson: resumeStateJson,
      onResumeStateChanged: onResumeStateChanged,
    );
  }

  Future<void> _putMultipart(
    String key,
    File source,
    int length, {
    required String contentType,
    TransferProgressCallback? onProgress,
    String? resumeStateJson,
    void Function(String resumeStateJson)? onResumeStateChanged,
  }) async {
    final wireKey = _wire(key);
    ({String uploadId, List<S3PartInfo> parts})? session;
    try {
      session = await _validateResume(wireKey, resumeStateJson);
      session ??= (
        uploadId: await _client.createMultipartUpload(
          wireKey,
          contentType: contentType,
        ),
        parts: <S3PartInfo>[],
      );
      // Publish the session BEFORE the first part goes up. This callback is
      // the only channel by which a caller ever learns the uploadId, and a
      // failure on part 1 is the likeliest failure of all - without this,
      // that session would be nameless: unabortable by abandonResume, absent
      // from key listings, and billing until a lifecycle rule that raw
      // buckets lack reaps it (orphan-prevention spec 5.5). Re-emitting a
      // resumed session's own state is a harmless idempotent write.
      onResumeStateChanged?.call(
        _resumeToJson(session.uploadId, session.parts),
      );
      final parts = [...session.parts];
      final totalParts = (length + partSizeBytes - 1) ~/ partSizeBytes;
      var bytesSent = parts.length * partSizeBytes;

      final raf = await source.open();
      try {
        for (var n = parts.length + 1; n <= totalParts; n++) {
          final offset = (n - 1) * partSizeBytes;
          await raf.setPosition(offset);
          final chunk = await raf.read(min(partSizeBytes, length - offset));
          final etag = await _client.uploadPart(
            wireKey,
            uploadId: session.uploadId,
            partNumber: n,
            bytes: chunk,
          );
          parts.add(S3PartInfo(partNumber: n, etag: etag));
          bytesSent = min(bytesSent + partSizeBytes, length);
          onResumeStateChanged?.call(_resumeToJson(session.uploadId, parts));
          onProgress?.call(bytesSent, length);
        }
      } finally {
        await raf.close();
      }

      await _client.completeMultipartUpload(
        wireKey,
        uploadId: session.uploadId,
        parts: parts,
      );
    } on CloudStorageException catch (e) {
      // With no persistence callback, nothing will ever replay this
      // session's resume state, so the failure must abort it or the
      // uploaded parts strand and bill until a lifecycle rule (which raw
      // buckets lack) reaps them (orphan-prevention spec 5.5). With a
      // callback, the persisted state resumes the session on retry.
      if (onResumeStateChanged == null) {
        await _abortQuietly(wireKey, session?.uploadId);
      }
      throw _map('put', key, e);
    } on FileSystemException catch (e) {
      if (onResumeStateChanged == null) {
        await _abortQuietly(wireKey, session?.uploadId);
      }
      throw MediaStoreException(
        'cannot read source for $key',
        kind: MediaStoreErrorKind.fatal,
        cause: e,
      );
    }
  }

  @override
  Future<void> abandonResume(String key, String? resumeStateJson) async {
    if (resumeStateJson == null) return;
    String? uploadId;
    try {
      final decoded = jsonDecode(resumeStateJson);
      if (decoded is Map<String, dynamic>) {
        final id = decoded['uploadId'];
        if (id is String) uploadId = id;
      }
    } on FormatException {
      return;
    }
    await _abortQuietly(_wire(key), uploadId);
  }

  @override
  Future<int> reapStaleUploadSessions({required DateTime olderThan}) async {
    final List<S3MultipartUploadInfo> uploads;
    try {
      uploads = await _client.listMultipartUploads(prefix: _wire('smv1/'));
    } on CloudStorageException catch (e) {
      throw _map('list-uploads', 'smv1/', e);
    }
    var aborted = 0;
    for (final upload in uploads) {
      if (!upload.initiated.isBefore(olderThan)) continue;
      try {
        await _client.abortMultipartUpload(
          upload.key,
          uploadId: upload.uploadId,
        );
        aborted++;
      } on Exception {
        // Best-effort per session; a miss stays for the next sweep.
      }
    }
    return aborted;
  }

  /// Parses and server-verifies a previous attempt's resume state. Returns
  /// null (after a best-effort abort) when the state is absent, malformed,
  /// sized differently, or no longer matches the server's part list.
  Future<({String uploadId, List<S3PartInfo> parts})?> _validateResume(
    String wireKey,
    String? resumeStateJson,
  ) async {
    if (resumeStateJson == null) return null;
    String? uploadId;
    try {
      final decoded = jsonDecode(resumeStateJson);
      if (decoded is! Map<String, Object?>) return null;
      uploadId = decoded['uploadId'] as String?;
      final recordedPartSize = (decoded['partSizeBytes'] as num?)?.toInt();
      final rawParts = decoded['parts'];
      if (uploadId == null ||
          recordedPartSize != partSizeBytes ||
          rawParts is! List) {
        await _abortQuietly(wireKey, uploadId);
        return null;
      }
      final recorded = <S3PartInfo>[
        for (final raw in rawParts.cast<Map<String, Object?>>())
          S3PartInfo(
            partNumber: (raw['n'] as num).toInt(),
            etag: raw['etag'] as String,
          ),
      ];
      final serverParts = await _client.listParts(wireKey, uploadId: uploadId);
      final serverByNumber = {
        for (final part in serverParts) part.partNumber: part.etag,
      };
      final consistent = recorded.every(
        (part) => serverByNumber[part.partNumber] == part.etag,
      );
      if (!consistent) {
        await _abortQuietly(wireKey, uploadId);
        return null;
      }
      return (uploadId: uploadId, parts: recorded);
    } catch (_) {
      // Malformed or wrongly-typed JSON (persisted resume state is
      // untrusted; bad casts throw TypeError, an Error), unknown uploadId,
      // or listParts failure: the resume point is unusable; start over.
      await _abortQuietly(wireKey, uploadId);
      return null;
    }
  }

  Future<void> _abortQuietly(String wireKey, String? uploadId) async {
    if (uploadId == null) return;
    try {
      await _client.abortMultipartUpload(wireKey, uploadId: uploadId);
    } on Exception {
      // Best-effort: an unaborted stray session expires server-side.
    }
  }

  String _resumeToJson(String uploadId, List<S3PartInfo> parts) => jsonEncode({
    'uploadId': uploadId,
    'partSizeBytes': partSizeBytes,
    'parts': [
      for (final part in parts) {'n': part.partNumber, 'etag': part.etag},
    ],
  });

  @override
  Future<void> getFile(
    String key,
    File destination, {
    TransferProgressCallback? onProgress,
  }) async {
    try {
      final info = await _client.headObject(_wire(key));
      if (info == null) {
        throw CloudStorageException('File not found in S3: $key');
      }
      final total = info.size;
      if (total == null || total <= downloadChunkBytes) {
        final bytes = await _client.getObject(_wire(key));
        await destination.writeAsBytes(bytes, flush: true);
        onProgress?.call(bytes.length, bytes.length);
        return;
      }
      final raf = await destination.open(mode: FileMode.write);
      try {
        var received = 0;
        while (received < total) {
          final end = min(received + downloadChunkBytes, total) - 1;
          final range = await _client.getObjectRange(
            _wire(key),
            start: received,
            endInclusive: end,
          );
          // A chunk that delivers nothing leaves `received` where it was, so
          // the loop would re-issue the identical request forever -- a silent
          // spin that downloads no bytes and never terminates (#1175). It
          // means the object is shorter than the HEAD claimed, or something
          // between here and the bucket is dropping the Range. Either way it
          // is a failed transfer, and the queue's retry is the right place to
          // deal with it.
          if (range.bytes.isEmpty) {
            // Thrown directly rather than through _map, which classifies by
            // message text and would land this in `fatal`. Transient is the
            // honest reading: an empty range says something on the path
            // between here and the bucket answered badly, not that the object
            // is permanently unusable, and the queue's backoff is the right
            // response. The retry restarts getFile from byte zero.
            throw MediaStoreException(
              'empty range for $key at byte $received of $total',
              kind: MediaStoreErrorKind.transient,
            );
          }
          await raf.writeFrom(range.bytes);
          received += range.bytes.length;
          onProgress?.call(received, total);
        }
        await raf.flush();
      } finally {
        await raf.close();
      }
    } on CloudStorageException catch (e) {
      throw _map('get', key, e);
    }
  }

  @override
  Future<void> getFileFrom(
    String key,
    File partial, {
    TransferProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    final info = await head(key);
    if (info == null) {
      throw MediaStoreException(
        'not found: $key',
        kind: MediaStoreErrorKind.notFound,
      );
    }
    final total = info.sizeBytes;
    if (total == null) {
      // No size to resume against: download it whole.
      await getFile(key, partial, onProgress: onProgress);
      return;
    }
    await appendRanges(
      key: key,
      partial: partial,
      total: total,
      chunkBytes: downloadChunkBytes,
      readRange: (start, end) async {
        try {
          final range = await _client.getObjectRange(
            _wire(key),
            start: start,
            endInclusive: end,
          );
          if (isWholeObject(
            range.bytes.length,
            wanted: end - start + 1,
            total: total,
          )) {
            throw WholeObjectAnswer(range.bytes);
          }
          return cutRangeAnswer(
            range.bytes,
            start: start,
            endInclusive: end,
            total: total,
          );
        } on CloudStorageException catch (e) {
          throw _map('get', key, e);
        }
      },
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
  }

  @override
  Future<Uint8List> getBytes(String key) async {
    try {
      // A missing object answers 404, which getObject reports as not found.
      return await _client.getObject(_wire(key));
    } on CloudStorageException catch (e) {
      throw _map('get', key, e);
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _client.deleteObject(_wire(key));
    } on CloudStorageException catch (e) {
      throw _map('delete', key, e);
    }
  }

  @override
  Stream<StoreObjectInfo> list(String keyPrefix) async* {
    final List<S3ObjectInfo> infos;
    try {
      infos = await _client.listObjects(prefix: _wire(keyPrefix));
    } on CloudStorageException catch (e) {
      throw _map('list', keyPrefix, e);
    }
    for (final info in infos) {
      yield StoreObjectInfo(
        key: info.key.startsWith(_keyPrefix)
            ? info.key.substring(_keyPrefix.length)
            : info.key,
        sizeBytes: info.size,
        lastModified: info.lastModified,
      );
    }
  }

  /// Classifies S3ApiClient's user-facing messages (see _throwFor and
  /// getObject in s3_api_client.dart) into the retry taxonomy.
  MediaStoreException _map(String op, String key, CloudStorageException e) {
    // Classify on the message alone. displayMessage folds in the provider's
    // own words, and a 500 whose Message reads "Access denied by policy" is
    // a server fault the queue should retry, not an auth failure it should
    // stop on. The wrapped message below uses displayMessage, so the
    // explanation still reaches the queue, the Transfers page and the media
    // health report.
    final message = e.message;
    final MediaStoreErrorKind kind;
    if (message.startsWith('File not found in S3')) {
      kind = MediaStoreErrorKind.notFound;
    } else if (message.contains('Access denied')) {
      kind = MediaStoreErrorKind.auth;
    } else if (message.contains('Could not reach')) {
      kind = MediaStoreErrorKind.transient;
    } else {
      kind = MediaStoreErrorKind.fatal;
    }
    return MediaStoreException(
      '$op $key failed: ${e.displayMessage}',
      kind: kind,
      cause: e,
    );
  }
}
