import 'dart:io';
import 'dart:typed_data';

import 'package:submersion/core/services/cloud_storage/webdav/chunked_upload.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_client.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_errors.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/media_streaming.dart';
import 'package:submersion/core/services/media_store/resumable_download.dart';

/// Retry classification for WebDAV failures in the media queue.
MediaStoreErrorKind mediaStoreKindFor(WebDavErrorCode code) => switch (code) {
  WebDavErrorCode.unauthorized ||
  WebDavErrorCode.forbidden ||
  WebDavErrorCode.untrustedCertificate => MediaStoreErrorKind.auth,
  WebDavErrorCode.notFound => MediaStoreErrorKind.notFound,
  WebDavErrorCode.unreachable ||
  WebDavErrorCode.server ||
  WebDavErrorCode.locked => MediaStoreErrorKind.transient,
  WebDavErrorCode.invalidConfig ||
  WebDavErrorCode.notWebDav ||
  WebDavErrorCode.redirected ||
  WebDavErrorCode.conflict ||
  WebDavErrorCode.tooLarge ||
  WebDavErrorCode.insufficientStorage ||
  WebDavErrorCode.unexpected => MediaStoreErrorKind.fatal,
};

/// Media store on a WebDAV server. Store keys (`smv1/objects/ab/<hash>.jpg`)
/// live under the configured folder. WebDAV needs real collections, so
/// parents are created on demand (the client caches them), and listing
/// walks with Depth 1 because `Depth: infinity` is often disabled.
class WebDavMediaObjectStore
    implements MediaObjectStore, RangeReadStore, ResumableDownloadStore {
  WebDavMediaObjectStore({
    required WebDavClient client,
    this.downloadChunkBytes = 8 * 1024 * 1024,
  }) : _client = client;

  final WebDavClient _client;

  /// Range size for [getFileFrom], so a cancel or a dropped connection
  /// costs at most one piece.
  final int downloadChunkBytes;

  String get _root => _client.config.folder;
  String _path(String key) => key.isEmpty ? _root : '$_root/$key';
  String _keyOf(String path) => path.substring(_root.length + 1);

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on WebDavException catch (e) {
      throw MediaStoreException(
        e.message,
        kind: mediaStoreKindFor(e.code),
        cause: e,
      );
    } on FileSystemException catch (e) {
      throw MediaStoreException(
        'Could not access the local file',
        kind: MediaStoreErrorKind.fatal,
        cause: e,
      );
    }
  }

  @override
  Future<StoreObjectInfo?> head(String key) => _guard(() async {
    final entry = await _client.stat(_path(key));
    if (entry == null || entry.isCollection) return null;
    return StoreObjectInfo(
      key: key,
      sizeBytes: entry.sizeBytes,
      lastModified: entry.lastModified,
    );
  });

  @override
  Future<void> putFile(
    String key,
    File source, {
    required String contentType,
    TransferProgressCallback? onProgress,
    String? resumeStateJson,
    void Function(String resumeStateJson)? onResumeStateChanged,
  }) => _guard(() async {
    final path = _path(key);
    final length = await source.length();
    if (ChunkedUpload.appliesTo(_client, length)) {
      final done = await ChunkedUpload(_client).upload(
        path,
        source,
        resumeStateJson: resumeStateJson,
        onResumeStateChanged: onResumeStateChanged,
        onProgress: onProgress,
      );
      if (done) return;
    }
    // Create the shard folder first (cached per client). Relying on the
    // 409 retry would send the whole body twice into every new shard, and a
    // server that answers 409 mid-body and closes the socket surfaces as a
    // transport error, never as the 409 the retry needs.
    await _client.ensureCollection(WebDavClient.parentOf(path));
    await _client.putFile(
      path,
      source,
      contentType: contentType,
      onProgress: onProgress,
    );
  });

  @override
  Future<void> getFile(
    String key,
    File destination, {
    TransferProgressCallback? onProgress,
  }) => _guard(
    () => _client.getToFile(_path(key), destination, onProgress: onProgress),
  );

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
    try {
      await appendRanges(
        key: key,
        partial: partial,
        total: total,
        chunkBytes: downloadChunkBytes,
        readRange: (start, end) => _rangeHonoured(key, start, end),
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
    } on _RangeIgnored {
      // A server that ignores Range sends the whole object every time:
      // fetched chunk by chunk, it would come down once per chunk. One
      // streamed download replaces the partial instead. It cannot stop part
      // way, so a cancel is honoured before it starts and after it ends.
      if (isCancelled?.call() ?? false) throw const DownloadCancelled();
      await getFile(key, partial, onProgress: onProgress);
      if (isCancelled?.call() ?? false) throw const DownloadCancelled();
    }
  }

  /// Bytes [start] to [endInclusive] of [key], or [_RangeIgnored] when the
  /// server answers with the whole object; it stops reading at once.
  Future<Uint8List> _rangeHonoured(String key, int start, int endInclusive) =>
      _guard(() async {
        final response = await _client.request(
          'GET',
          _client.uriFor(_path(key)),
          headers: {'Range': 'bytes=$start-$endInclusive'},
        );
        if (response.statusCode == 200) {
          // Listening and cancelling at once stops the rest coming.
          await response.stream.listen(null).cancel();
          throw const _RangeIgnored();
        }
        final read = BytesBuilder(copy: false);
        await for (final chunk in response.stream) {
          read.add(chunk);
          if (read.length >= endInclusive - start + 1) break;
        }
        return rangeOfAnswer(
          response.statusCode,
          read.takeBytes(),
          start: start,
          endInclusive: endInclusive,
        );
      });

  @override
  Future<Uint8List> getBytes(String key) =>
      _guard(() => _client.getBytes(_path(key)));

  /// One byte range of [key], for the media stream relay (issue #4162).
  @override
  Future<Uint8List> readRange(
    String key, {
    required int start,
    required int endInclusive,
  }) => _guard(() async {
    final response = await _client.request(
      'GET',
      _client.uriFor(_path(key)),
      headers: {'Range': 'bytes=$start-$endInclusive'},
    );
    // A server that ignores Range sends the whole object (200): read only
    // as far as the range's end, and stop the rest coming (a video is large
    // and this runs once per piece the player asks for). A 206 starts at
    // [start], so it needs no more than the range's length.
    final needed = response.statusCode == 200
        ? endInclusive + 1
        : endInclusive - start + 1;
    final read = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      read.add(chunk);
      if (read.length >= needed) break;
    }
    return rangeOfAnswer(
      response.statusCode,
      read.takeBytes(),
      start: start,
      endInclusive: endInclusive,
    );
  });

  @override
  Future<void> delete(String key) => _guard(() => _client.delete(_path(key)));

  @override
  Future<void> abandonResume(String key, String? resumeStateJson) async {
    await ChunkedUpload(_client).abandon(resumeStateJson);
  }

  @override
  Stream<StoreObjectInfo> list(String keyPrefix) async* {
    final slash = keyPrefix.lastIndexOf('/');
    final dir = slash < 0 ? '' : keyPrefix.substring(0, slash);
    final namePrefix = keyPrefix.substring(slash + 1);
    yield* _walk(dir, namePrefix, recursive: namePrefix.isEmpty);
  }

  Stream<StoreObjectInfo> _walk(
    String dir,
    String namePrefix, {
    required bool recursive,
  }) async* {
    final List<WebDavEntry> children;
    try {
      children = await _guard(() => _client.listChildren(_path(dir)));
    } on MediaStoreException catch (e) {
      if (e.kind == MediaStoreErrorKind.notFound) return;
      rethrow;
    }
    for (final entry in children) {
      if (entry.isCollection) {
        if (recursive) yield* _walk(_keyOf(entry.path), '', recursive: true);
      } else if (entry.name.startsWith(namePrefix)) {
        yield StoreObjectInfo(
          key: _keyOf(entry.path),
          sizeBytes: entry.sizeBytes,
          lastModified: entry.lastModified,
        );
      }
    }
  }

  @override
  Future<int> reapStaleUploadSessions({required DateTime olderThan}) async {
    return _guard(() => ChunkedUpload(_client).reapStale(olderThan));
  }
}

/// A server answered a ranged GET with the whole object.
class _RangeIgnored implements Exception {
  const _RangeIgnored();
}
