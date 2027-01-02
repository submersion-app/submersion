import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:submersion/core/services/media_store/media_object_store.dart';

/// Test double: byte-map-backed store with one-shot failure injection.
class InMemoryMediaObjectStore implements MediaObjectStore {
  final Map<String, List<int>> objects = {};
  final Map<String, DateTime> modified = {};

  /// When set, the next operation throws it once and clears the field.
  Exception? failNextWith;

  /// When set, the next delete throws it once and clears the field. Unlike
  /// [failNextWith] this targets delete specifically, so a test can fail a
  /// best-effort GC delete without tripping the preceding putFile/head.
  Exception? failDeleteWith;

  /// When set, deleting this key throws once and clears the field.
  String? failDeleteOf;

  /// When set, putFile fires onResumeStateChanged with this JSON once per
  /// call (pipeline wiring tests).
  String? emitResumeState;

  /// When set, the next getFile writes these bytes to the destination and
  /// then throws (models a chunked download dying mid-transfer, which
  /// leaves a partial file behind).
  List<int>? partialGetThenFail;

  /// The resumeStateJson the last putFile call received.
  String? lastResumeStateJsonIn;

  /// Every key getFile was asked for, in order. Lets a test assert that an
  /// expensive object (a whole video) was never downloaded, which a null
  /// return value alone cannot distinguish from a download-then-discard.
  final getFileKeys = <String>[];

  /// Every key getBytes was asked for, in order: a browser's downloads.
  final getBytesKeys = <String>[];

  void _maybeFail() {
    final e = failNextWith;
    if (e != null) {
      failNextWith = null;
      throw e;
    }
  }

  /// Called as head is asked for a key, before it answers.
  FutureOr<void> Function(String key)? onHead;

  @override
  Future<StoreObjectInfo?> head(String key) async {
    _maybeFail();
    await onHead?.call(key);
    final bytes = objects[key];
    if (bytes == null) return null;
    return StoreObjectInfo(
      key: key,
      sizeBytes: bytes.length,
      lastModified: modified[key] ?? DateTime.now(),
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
    _maybeFail();
    lastResumeStateJsonIn = resumeStateJson;
    final bytes = await source.readAsBytes();
    objects[key] = bytes;
    modified[key] = DateTime.now();
    final emit = emitResumeState;
    if (emit != null) onResumeStateChanged?.call(emit);
    onProgress?.call(bytes.length, bytes.length);
    await onPut?.call(key);
  }

  /// Called after each object is stored, before putFile returns.
  FutureOr<void> Function(String key)? onPut;

  @override
  Future<void> getFile(
    String key,
    File destination, {
    TransferProgressCallback? onProgress,
  }) async {
    getFileKeys.add(key);
    _maybeFail();
    final partial = partialGetThenFail;
    if (partial != null) {
      partialGetThenFail = null;
      await destination.writeAsBytes(partial, flush: true);
      throw const MediaStoreException(
        'connection lost mid-download',
        kind: MediaStoreErrorKind.transient,
      );
    }
    final bytes = objects[key];
    if (bytes == null) {
      throw MediaStoreException(
        'not found: $key',
        kind: MediaStoreErrorKind.notFound,
      );
    }
    await destination.writeAsBytes(bytes, flush: true);
    onProgress?.call(bytes.length, bytes.length);
  }

  @override
  Future<Uint8List> getBytes(String key) async {
    getBytesKeys.add(key);
    _maybeFail();
    final bytes = objects[key];
    if (bytes == null) {
      throw MediaStoreException(
        'not found: $key',
        kind: MediaStoreErrorKind.notFound,
      );
    }
    return Uint8List.fromList(bytes);
  }

  /// Called after each successful delete, so a test can change state
  /// between two deletes of one sweep.
  FutureOr<void> Function(String key)? onDelete;

  @override
  Future<void> delete(String key) async {
    _maybeFail();
    final e = failDeleteWith;
    if (e != null) {
      failDeleteWith = null;
      throw e;
    }
    if (failDeleteOf == key) {
      failDeleteOf = null;
      throw Exception('could not delete $key');
    }
    objects.remove(key);
    modified.remove(key);
    await onDelete?.call(key);
  }

  /// (key, resumeStateJson) pairs abandonResume was called with.
  final abandonResumeCalls = <(String, String?)>[];

  /// Returned (then zeroed) by the next reapStaleUploadSessions call.
  int staleSessionCount = 0;

  @override
  Future<int> reapStaleUploadSessions({required DateTime olderThan}) async {
    _maybeFail();
    final n = staleSessionCount;
    staleSessionCount = 0;
    return n;
  }

  @override
  Future<void> abandonResume(String key, String? resumeStateJson) async {
    abandonResumeCalls.add((key, resumeStateJson));
  }

  @override
  Stream<StoreObjectInfo> list(String keyPrefix) async* {
    _maybeFail();
    // Snapshot: real adapters list server-side pages, so a caller deleting
    // objects mid-stream (the verify sweep) must not perturb the listing.
    for (final entry in objects.entries.toList()) {
      if (entry.key.startsWith(keyPrefix)) {
        yield StoreObjectInfo(
          key: entry.key,
          sizeBytes: entry.value.length,
          lastModified: modified[entry.key] ?? DateTime.now(),
        );
      }
    }
  }
}
