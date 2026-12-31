import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:googleapis_auth/googleapis_auth.dart' as gauth;
import 'package:http/http.dart' as http;

import 'package:submersion/core/services/cloud_storage/google_drive/google_drive_access.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/media_streaming.dart';
import 'package:submersion/core/services/media_store/resumable_download.dart';

/// Google Drive-backed media object store (design spec section 8.2), raw
/// REST over an authenticated client. One folder in appDataFolder holds
/// every object; the file NAME is the full store key (Drive names allow
/// '/'). ALL uploads go through resumable sessions - one code path for
/// photos and videos - with resume via the `Content-Range: bytes */total`
/// probe. [chunkSizeBytes] must be a multiple of 256 KiB (Drive rule).
class GoogleDriveMediaObjectStore
    implements
        MediaObjectStore,
        DuplicateKeyStore,
        RangeReadStore,
        ResumableDownloadStore {
  /// [clientSupplier] is asked for the authenticator's *current* client on
  /// every request. It must not be replaced by a captured client: the
  /// Google authenticators close and replace theirs on every re-auth
  /// (GoogleSignInAuthenticator._installClient / signOut /
  /// handleAuthFailure, DesktopOAuthAuthenticator._teardownClient), and
  /// the runtime holding this store outlives all of them, so a captured
  /// client goes dead at the first token refresh and every later transfer
  /// throws "Client is already closed". Null means no Google session is
  /// available right now.
  ///
  /// [onAuthRejected] is told which client Drive answered 401 to, or whose
  /// refresh Google refused, so its owner can refresh the token; it answers
  /// whether a fresh client is now available, and the request is then
  /// retried once. Without it an expired token failed every transfer as an
  /// auth error until something else replaced the client (#3602). It also
  /// hears of a client refused for lacking the Drive scope, so that grant is
  /// dropped, but that request is not retried: a refresh cannot add a scope.
  GoogleDriveMediaObjectStore({
    required Future<http.Client?> Function() clientSupplier,
    Future<bool> Function(http.Client rejected)? onAuthRejected,
    this.folderName = 'submersion-media',
    this.chunkSizeBytes = 8 * 1024 * 1024,
    String apiBase = 'https://www.googleapis.com',
  }) : _clientSupplier = clientSupplier,
       _onAuthRejected = onAuthRejected,
       _apiBase = apiBase;

  /// For tests and any caller that owns the client's lifetime outright.
  /// Production callers must use the default constructor so the store
  /// follows re-auth.
  @visibleForTesting
  GoogleDriveMediaObjectStore.withClient(
    http.Client client, {
    String folderName = 'submersion-media',
    int chunkSizeBytes = 8 * 1024 * 1024,
    String apiBase = 'https://www.googleapis.com',
  }) : this(
         clientSupplier: () async => client,
         folderName: folderName,
         chunkSizeBytes: chunkSizeBytes,
         apiBase: apiBase,
       );

  final Future<http.Client?> Function() _clientSupplier;
  final Future<bool> Function(http.Client rejected)? _onAuthRejected;
  final String folderName;
  final int chunkSizeBytes;
  final String _apiBase;

  String? _folderId;

  /// The client [_folderId] was found through, compared by identity. This
  /// store outlives a sign-in, and a new client can be another account's,
  /// whose appDataFolder does not hold that folder. The cost is one lookup
  /// after each token refresh.
  http.Client? _folderClient;

  @override
  Future<StoreObjectInfo?> head(String key) async {
    final found = await _findByKey(key);
    if (found == null) return null;
    return StoreObjectInfo(
      key: key,
      sizeBytes: found.size,
      lastModified: found.modified ?? DateTime.now(),
    );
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

    var sessionUri = _parseResume(resumeStateJson, length);
    var offset = 0;
    if (sessionUri != null) {
      final probed = await _probeSession(sessionUri, key, length);
      if (probed == null) {
        sessionUri = null; // stale session: start over
      } else if (probed == length) {
        onProgress?.call(length, length);
        return; // the previous attempt actually completed
      } else {
        offset = probed;
      }
    }
    sessionUri ??= await _startSession(key, contentType);
    if (offset == 0) {
      onResumeStateChanged?.call(_resumeToJson(sessionUri, length));
    }

    final raf = await source.open();
    try {
      while (offset < length) {
        await raf.setPosition(offset);
        final chunk = await raf.read(min(chunkSizeBytes, length - offset));
        final end = offset + chunk.length - 1;
        final response = await _send(
          http.Request('PUT', Uri.parse(sessionUri))
            ..headers['Content-Range'] = 'bytes $offset-$end/$length'
            ..bodyBytes = chunk,
        );
        if (response.statusCode != 308 &&
            response.statusCode != 200 &&
            response.statusCode != 201) {
          throw _forStatus('put', key, response);
        }
        offset += chunk.length;
        onResumeStateChanged?.call(_resumeToJson(sessionUri, length));
        onProgress?.call(offset, length);
      }
    } on FileSystemException catch (e) {
      throw MediaStoreException(
        'cannot read source for $key',
        kind: MediaStoreErrorKind.fatal,
        cause: e,
      );
    } finally {
      await raf.close();
    }
  }

  /// The server-confirmed byte count for a session, null when the session
  /// is stale, or the total when the upload already completed.
  ///
  /// Throws on a transient failure, which says nothing about the session:
  /// starting over would drop the progress and delete an upload that finished.
  Future<int?> _probeSession(String sessionUri, String key, int total) async {
    final response = await _send(
      http.Request('PUT', Uri.parse(sessionUri))
        ..headers['Content-Range'] = 'bytes */$total',
    );
    if (response.statusCode == 200 || response.statusCode == 201) return total;
    if (response.statusCode != 308) {
      final failure = _forStatus('check upload of', key, response);
      if (failure.kind == MediaStoreErrorKind.transient) throw failure;
      return null;
    }
    final range = response.headers['range'];
    if (range == null) return 0;
    final match = RegExp(r'bytes=0-(\d+)').firstMatch(range);
    return match == null ? 0 : int.parse(match.group(1)!) + 1;
  }

  Future<String> _startSession(String key, String contentType) async {
    final folderId = await _ensureFolder();
    // Content-addressed keys never change content; a leftover file for the
    // same key can only be interrupted garbage - replace it.
    final existing = await _findByKey(key);
    if (existing != null) await _deleteById(existing.id);

    final response = await _send(
      http.Request(
          'POST',
          Uri.parse('$_apiBase/upload/drive/v3/files?uploadType=resumable'),
        )
        ..headers['Content-Type'] = 'application/json; charset=utf-8'
        ..headers['X-Upload-Content-Type'] = contentType
        ..body = jsonEncode({
          'name': key,
          'parents': [folderId],
        }),
    );
    if (response.statusCode != 200) {
      throw _forStatus('start session for', key, response);
    }
    final location = response.headers['location'];
    if (location == null || location.isEmpty) {
      throw MediaStoreException(
        'Drive returned no session URI for $key',
        kind: MediaStoreErrorKind.fatal,
      );
    }
    return location;
  }

  String? _parseResume(String? json, int length) {
    if (json == null) return null;
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map<String, Object?>) return null;
      if ((decoded['totalBytes'] as num?)?.toInt() != length) return null;
      if ((decoded['chunkSizeBytes'] as num?)?.toInt() != chunkSizeBytes) {
        return null;
      }
      return decoded['sessionUri'] as String?;
    } on Exception {
      return null;
    }
  }

  String _resumeToJson(String sessionUri, int total) => jsonEncode({
    'sessionUri': sessionUri,
    'totalBytes': total,
    'chunkSizeBytes': chunkSizeBytes,
  });

  @override
  Future<void> getFile(
    String key,
    File destination, {
    TransferProgressCallback? onProgress,
  }) async {
    final found = await _findByKey(key);
    if (found == null) {
      throw MediaStoreException(
        'not found: $key',
        kind: MediaStoreErrorKind.notFound,
      );
    }
    final total = found.size;
    if (total == null || total <= chunkSizeBytes) {
      final response = await _send(
        http.Request(
          'GET',
          Uri.parse('$_apiBase/drive/v3/files/${found.id}?alt=media'),
        ),
      );
      if (response.statusCode != 200) {
        throw _forStatus('get', key, response);
      }
      await destination.writeAsBytes(response.bodyBytes, flush: true);
      onProgress?.call(response.bodyBytes.length, response.bodyBytes.length);
      return;
    }
    final raf = await destination.open(mode: FileMode.write);
    try {
      var received = 0;
      while (received < total) {
        final end = min(received + chunkSizeBytes, total) - 1;
        final response = await _send(
          http.Request(
            'GET',
            Uri.parse('$_apiBase/drive/v3/files/${found.id}?alt=media'),
          )..headers['Range'] = 'bytes=$received-$end',
        );
        if (response.statusCode != 206 && response.statusCode != 200) {
          throw _forStatus('get range of', key, response);
        }
        await raf.writeFrom(response.bodyBytes);
        received += response.bodyBytes.length;
        onProgress?.call(received, total);
      }
      await raf.flush();
    } finally {
      await raf.close();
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
      chunkBytes: chunkSizeBytes,
      readRange: (start, end) async {
        final response = await _rangeAnswer(key, start, end);
        if (response.statusCode == 200 &&
            isWholeObject(
              response.bodyBytes.length,
              wanted: end - start + 1,
              total: total,
            )) {
          throw WholeObjectAnswer(response.bodyBytes);
        }
        return rangeOfAnswer(
          response.statusCode,
          response.bodyBytes,
          start: start,
          endInclusive: end,
        );
      },
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
  }

  @override
  Future<Uint8List> getBytes(String key) async {
    final found = await _findByKey(key);
    if (found == null) {
      throw MediaStoreException(
        'not found: $key',
        kind: MediaStoreErrorKind.notFound,
      );
    }
    final response = await _send(
      http.Request(
        'GET',
        Uri.parse('$_apiBase/drive/v3/files/${found.id}?alt=media'),
      ),
    );
    if (response.statusCode != 200) {
      throw _forStatus('get', key, response);
    }
    return response.bodyBytes;
  }

  @override
  Future<void> delete(String key) async {
    final found = await _findByKey(key);
    if (found == null) return; // idempotent
    await _deleteById(found.id);
  }

  @override
  Future<int> deleteExtraCopies(
    String key, {
    bool Function()? mayDelete,
  }) async {
    final files = await _filesByKey(key);
    // Distinct by id: only separate files count as copies.
    final byId = {for (final f in files) f.id: f};
    if (byId.length < 2) return 0;
    // Keep the newest; the bytes are identical, so which one is moot, but a
    // stable choice keeps two devices sweeping at once from each deleting a
    // different survivor.
    final ordered = byId.values.toList()
      ..sort((a, b) {
        final am = a.modified, bm = b.modified;
        if (am == null || bm == null) return a.id.compareTo(b.id);
        final byTime = bm.compareTo(am);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
    var removed = 0;
    for (final extra in ordered.skip(1)) {
      if (mayDelete != null && !mayDelete()) break;
      await _deleteById(extra.id);
      removed++;
    }
    return removed;
  }

  @override
  Future<void> abandonResume(String key, String? resumeStateJson) async {
    // Upload sessions expire server-side; nothing to abort.
  }

  @override
  Future<int> reapStaleUploadSessions({required DateTime olderThan}) async {
    // Upload sessions expire server-side; nothing to reap.
    return 0;
  }

  Future<void> _deleteById(String id) async {
    final response = await _send(
      http.Request('DELETE', Uri.parse('$_apiBase/drive/v3/files/$id')),
    );
    if (response.statusCode != 204 &&
        response.statusCode != 200 &&
        response.statusCode != 404) {
      throw _forStatus('delete', id, response);
    }
  }

  @override
  Stream<StoreObjectInfo> list(String keyPrefix) async* {
    final folderId = await _ensureFolder();
    final files = await _query("'$folderId' in parents and trashed = false");
    for (final file in files) {
      if (!file.name.startsWith(keyPrefix)) continue;
      yield StoreObjectInfo(
        key: file.name,
        sizeBytes: file.size,
        lastModified: file.modified ?? DateTime.now(),
      );
    }
  }

  Future<String> _ensureFolder() async {
    final client = await _resolveClient();
    final cached = _folderId;
    if (cached != null && identical(client, _folderClient)) return cached;
    final folderId = await _lookUpOrCreateFolder();
    _folderClient = client;
    return _folderId = folderId;
  }

  Future<String> _lookUpOrCreateFolder() async {
    final query =
        "name = '$folderName' "
        "and mimeType = 'application/vnd.google-apps.folder' "
        "and 'appDataFolder' in parents and trashed = false";
    final found = await _query(query);
    if (found.isNotEmpty) return found.first.id;
    final response = await _send(
      http.Request('POST', Uri.parse('$_apiBase/drive/v3/files'))
        ..headers['Content-Type'] = 'application/json; charset=utf-8'
        ..body = jsonEncode({
          'name': folderName,
          'mimeType': 'application/vnd.google-apps.folder',
          'parents': ['appDataFolder'],
        }),
    );
    if (response.statusCode != 200) {
      throw _forStatus('create folder for', folderName, response);
    }
    final decoded = jsonDecode(response.body) as Map<String, Object?>;
    return decoded['id'] as String;
  }

  /// File ids of the objects a player is streaming, so each chunk of a
  /// video is one GET rather than a folder query and a GET.
  final Map<String, String> _streamIds = {};

  /// One byte range of [key], for the media stream relay (issue #4162).
  @override
  Future<Uint8List> readRange(
    String key, {
    required int start,
    required int endInclusive,
  }) async {
    final response = await _rangeAnswer(key, start, endInclusive);
    return rangeOfAnswer(
      response.statusCode,
      response.bodyBytes,
      start: start,
      endInclusive: endInclusive,
    );
  }

  /// A ranged GET of [key]'s bytes [start] to [endInclusive], as the server
  /// answered it (206, or 200 when it ignored the range).
  Future<http.Response> _rangeAnswer(
    String key,
    int start,
    int endInclusive,
  ) async {
    final cachedId = _streamIds[key];
    var response = await _rangeGet(
      cachedId ?? await _streamIdFor(key),
      start,
      endInclusive,
    );
    if (response.statusCode == 404 && cachedId != null) {
      // Replaced since it was looked up: look it up once more.
      _streamIds.remove(key);
      response = await _rangeGet(await _streamIdFor(key), start, endInclusive);
    }
    if (response.statusCode != 206 && response.statusCode != 200) {
      throw _forStatus('read range of', key, response);
    }
    return response;
  }

  Future<String> _streamIdFor(String key) async {
    final found = await _findByKey(key);
    if (found == null) {
      throw MediaStoreException(
        'not found: $key',
        kind: MediaStoreErrorKind.notFound,
      );
    }
    return _streamIds[key] = found.id;
  }

  Future<http.Response> _rangeGet(String id, int start, int endInclusive) =>
      _send(
        http.Request('GET', Uri.parse('$_apiBase/drive/v3/files/$id?alt=media'))
          ..headers['Range'] = 'bytes=$start-$endInclusive',
      );

  Future<_DriveFile?> _findByKey(String key) async {
    final files = await _filesByKey(key);
    return files.isEmpty ? null : files.first;
  }

  /// Every file in the media folder named [key]. Drive allows several.
  Future<List<_DriveFile>> _filesByKey(String key) async {
    final folderId = await _ensureFolder();
    final escaped = key.replaceAll("'", r"\'");
    return _query(
      "name = '$escaped' and '$folderId' in parents and trashed = false",
    );
  }

  /// Drive's documented per-page maximum, requested explicitly so a large
  /// media folder needs as few round trips as possible.
  static const _queryPageSize = 1000;

  /// Every file matching [q], following Drive's `nextPageToken` to
  /// exhaustion.
  ///
  /// files.list serves one page at a time (100 results by default, 1000
  /// max) and reports the rest only through `nextPageToken`. A single call
  /// hid every media object past the cap from [list], and could return a
  /// short or empty first page for a name lookup -- which [_findByKey]
  /// would read as "absent" and re-upload.
  ///
  /// `nextPageToken` has to be named in `fields` alongside `files(...)`:
  /// the projection applies to the whole response, so asking only for
  /// `files(...)` strips the token and the loop would stop after one page.
  Future<List<_DriveFile>> _query(String q) async {
    final results = <_DriveFile>[];
    String? pageToken;
    do {
      final uri = Uri.parse('$_apiBase/drive/v3/files').replace(
        queryParameters: {
          'spaces': 'appDataFolder',
          'q': q,
          'pageSize': '$_queryPageSize',
          'pageToken': ?pageToken,
          'fields': 'nextPageToken,files(id,name,modifiedTime,size)',
        },
      );
      final response = await _send(http.Request('GET', uri));
      if (response.statusCode != 200) {
        throw _forStatus('query', q, response);
      }
      final decoded = jsonDecode(response.body) as Map<String, Object?>;
      final files = decoded['files'] as List<Object?>? ?? const [];
      for (final raw in files.cast<Map<String, Object?>>()) {
        results.add(
          _DriveFile(
            id: raw['id'] as String,
            name: raw['name'] as String,
            size: int.tryParse(raw['size'] as String? ?? ''),
            modified: DateTime.tryParse(raw['modifiedTime'] as String? ?? ''),
          ),
        );
      }
      // An empty token means the same thing as an absent one; treating it
      // as a real token would re-issue the first page forever.
      final next = decoded['nextPageToken'] as String?;
      pageToken = (next == null || next.isEmpty) ? null : next;
    } while (pageToken != null);
    return results;
  }

  Future<http.Response> _send(http.Request request) async {
    final client = await _resolveClient();
    final response = await _sendWith(client, request);
    final onAuthRejected = _onAuthRejected;
    if (response.statusCode != 401 || onAuthRejected == null) return response;
    final bool refreshed;
    try {
      refreshed = await onAuthRejected(client);
    } on Exception catch (e) {
      // Same treatment as a supplier that fails to produce a client: the
      // refresh could not run right now, which says nothing about the grant.
      throw MediaStoreException(
        'Could not refresh the Google Drive sign-in',
        kind: MediaStoreErrorKind.transient,
        cause: e,
      );
    }
    if (!refreshed) return response;
    return _sendWith(await _resolveClient(), _copyOf(request));
  }

  /// A sent request cannot be sent again, so a retry is a copy. Every request
  /// here carries its whole body in memory, so nothing is lost.
  static http.Request _copyOf(http.Request request) =>
      http.Request(request.method, request.url)
        ..headers.addAll(request.headers)
        ..bodyBytes = request.bodyBytes;

  /// Sends [request], and once more on a 400 that did not come from Drive.
  /// One such answer to the marker read would otherwise hold the whole
  /// transfer queue (issue #6300).
  ///
  /// Not a POST: the 400 can be meant for an earlier request on the same
  /// connection, so this one may have gone through, and a second POST would
  /// create a second media folder.
  Future<http.Response> _sendWith(
    http.Client client,
    http.Request request,
  ) async {
    final response = await _attempt(client, request);
    if (request.method == 'POST' || !_isBareBadRequest(response)) {
      return response;
    }
    return _attempt(client, _copyOf(request));
  }

  Future<http.Response> _attempt(
    http.Client client,
    http.Request request,
  ) async {
    try {
      return await http.Response.fromStream(await client.send(request));
    } on gauth.AccessDeniedException catch (e) {
      // The auth client raises this itself for a response carrying
      // www-authenticate, so Google's rejections never arrive as a status. A
      // 401 is put back into one for [_send]'s refresh; reported as a failure
      // to reach Drive it was retried forever and never refreshed.
      if (isMissingDriveScope(e)) {
        await _dropRefusedGrant(client);
        // No cause: the queue stores toString, which appends it, and it is
        // the raw challenge header.
        throw const MediaStoreException(
          googleDriveAccessNotAllowed,
          kind: MediaStoreErrorKind.auth,
        );
      }
      return http.Response('', 401);
    } on Exception catch (e) {
      // The desktop client refreshes before it sends, so a dead grant fails
      // here. It goes the same way as a 401: nothing else ever drops it.
      if (isRevokedDriveGrant(e)) return http.Response('', 401);
      throw MediaStoreException(
        'Could not reach Google Drive',
        kind: MediaStoreErrorKind.transient,
        cause: e,
      );
    }
  }

  /// Reports [client] so its grant is dropped and the account reads as not
  /// signed in, which offers the sign-in again. Best effort: the refusal is
  /// the error to report whether or not the drop worked.
  Future<void> _dropRefusedGrant(http.Client client) async {
    try {
      await _onAuthRejected?.call(client);
    } on Exception {
      // The caller reports the refusal itself.
    }
  }

  /// The authenticator's client as of right now. Resolved per request so a
  /// re-auth that swapped the client is picked up transparently; see the
  /// constructor.
  Future<http.Client> _resolveClient() async {
    final http.Client? client;
    try {
      client = await _clientSupplier();
    } on Exception catch (e) {
      throw MediaStoreException(
        'Could not reach Google Drive',
        kind: MediaStoreErrorKind.transient,
        cause: e,
      );
    }
    if (client == null) {
      throw const MediaStoreException(
        'No Google Drive session; sign in again',
        kind: MediaStoreErrorKind.auth,
      );
    }
    return client;
  }

  MediaStoreException _forStatus(
    String op,
    String subject,
    http.Response response,
  ) {
    final status = response.statusCode;
    final MediaStoreErrorKind kind;
    if (status == 401 || status == 403) {
      kind = MediaStoreErrorKind.auth;
    } else if (status == 404) {
      kind = MediaStoreErrorKind.notFound;
    } else if (status == 429 || status >= 500 || _isBareBadRequest(response)) {
      kind = MediaStoreErrorKind.transient;
    } else {
      kind = MediaStoreErrorKind.fatal;
    }
    final reason = _errorReason(response.body);
    final detail =
        'Drive $op $subject failed (HTTP $status)'
        '${reason != null ? ': $reason' : ''}';
    if (status == 401) {
      // A 401 reaching here has already outlived the one refresh [_send]
      // allows, so the sign-in itself is gone. The transfer queue shows the
      // message as is, and an HTTP status tells the diver nothing about how
      // to recover; the detail stays on the cause for the log.
      return MediaStoreException(
        'Google Drive sign-in expired. Please sign in again.',
        kind: kind,
        cause: detail,
      );
    }
    return MediaStoreException(detail, kind: kind);
  }

  /// Whether [response] is a 400 without the `error` every Drive API error
  /// carries. That is Google's front end refusing the request as malformed,
  /// which says nothing about the object asked for.
  static bool _isBareBadRequest(http.Response response) {
    if (response.statusCode != 400) return false;
    try {
      final decoded = jsonDecode(response.body);
      return decoded is! Map<String, Object?> || decoded['error'] == null;
    } on FormatException {
      return true;
    }
  }

  /// Google's own explanation for the failure, pulled from the `{"error":
  /// {"message": "..."}}` envelope every Drive API error response uses.
  ///
  /// Null when the body isn't that shape (an empty body, HTML from a proxy,
  /// or anything else unparseable), so a bad body degrades to the bare
  /// status code the caller already had, rather than surfacing raw JSON or
  /// throwing while building the error message itself.
  static String? _errorReason(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, Object?>) return null;
      final error = decoded['error'];
      if (error is! Map<String, Object?>) return null;
      final message = error['message'];
      return message is String ? message : null;
    } on FormatException {
      return null;
    }
  }
}

class _DriveFile {
  const _DriveFile({
    required this.id,
    required this.name,
    this.size,
    this.modified,
  });

  final String id;
  final String name;
  final int? size;
  final DateTime? modified;
}
