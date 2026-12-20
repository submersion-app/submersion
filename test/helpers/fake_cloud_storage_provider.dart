import 'dart:async';
import 'dart:typed_data';

import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';

/// In-memory [CloudStorageProvider] for tests. Files are keyed by name, so the
/// canonical sync file maps to a single stable id across uploads.
class FakeCloudStorageProvider extends CloudStorageProvider
    with CloudStorageProviderMixin {
  /// Overridable so tests can model two distinct backends (e.g. an old 's3'
  /// and a new 'icloud') for backend-switch scenarios. Defaults preserve the
  /// long-standing 'fake' identity for existing callers.
  FakeCloudStorageProvider({
    String providerId = 'fake',
    String providerName = 'Fake',
  }) : _providerId = providerId,
       _providerName = providerName;

  final String _providerId;
  final String _providerName;

  final Map<String, _FakeFile> _files = {};
  bool authenticated = true;
  bool available = true;

  int get fileCount => _files.length;
  Uint8List? bytesOf(String name) => _files[name]?.data;

  /// Counts every call to [uploadFile], including those that throw.
  int uploadAttempts = 0;

  /// When true, [uploadFile] throws, modelling an offline/denied provider.
  bool failUploads = false;

  /// Thrown by [uploadFile] when [failUploads] is set, in place of the
  /// generic message: tests model a permission refusal with it.
  CloudStorageException? uploadException;

  /// When true, [uploadFile] WRITES the file and then throws
  /// [TimeoutException], modelling a PUT that landed server-side while the
  /// response was lost.
  bool timeoutUploadsAfterWrite = false;

  /// When true, [deleteFile] throws, modelling an offline/denied provider.
  bool failDeletes = false;

  /// When true, [listFiles] throws, modelling the listing timeout that left a
  /// wipe silently incomplete while the UI still claimed success (issue #1032).
  bool failLists = false;

  /// When true, every cloud call returns a future that NEVER completes,
  /// modelling a stalled connection. Callers that run behind a non-dismissible
  /// UI must bound these themselves or the user is stranded (PR #1033 review).
  bool hangOperations = false;

  /// When true, only [downloadFile] hangs. Lets a test stall ONE manifest read
  /// while the folder listing still succeeds.
  bool hangDownloads = false;

  /// A future that never completes and schedules no timer, so a test can await
  /// a caller's own timeout without leaving pending timers behind.
  Future<T> _hang<T>() => Completer<T>().future;

  /// When true, [downloadFile] throws, modelling a transient read failure.
  bool failDownloads = false;

  /// Thrown instead of the default when [failDownloads] or [failLists] is
  /// set, for a test that needs a particular failure.
  CloudStorageException? readException;

  /// When set, a download whose file id this matches throws: the same failure
  /// as [failDownloads], for one kind of file. Throws [downloadFailure].
  bool Function(String fileId)? failDownloadsWhere;

  /// What [failDownloadsWhere] throws.
  Object downloadFailure = const CloudStorageException(
    'download failed (test)',
  );

  /// Ordered log of cloud operations, for asserting protocol order (e.g.
  /// "marker written before wipe"). File ids equal filenames in this fake.
  /// Entries: `upload:<name>`, `delete:<name>`, `list`.
  final List<String> operationLog = [];

  /// When true, [listFiles] reports no sizes, as a WebDAV server that omits
  /// `getcontentlength` does.
  bool omitListedSizes = false;

  /// Seed a file as though another device had uploaded it.
  void seedFile(String name, Uint8List data, {DateTime? modified}) {
    _files[name] = _FakeFile(data, modified ?? DateTime.now());
  }

  /// Bytes of the single sync payload file present, regardless of its
  /// per-device filename (`submersion_sync_<deviceId>.json`) or the legacy
  /// canonical name. Convenience for export-shape assertions in tests.
  Uint8List? syncFileBytes() {
    for (final e in _files.entries) {
      if (e.key.startsWith(CloudStorageProviderMixin.syncFilePrefix) ||
          e.key == CloudStorageProviderMixin.canonicalSyncFileName) {
        return e.value.data;
      }
    }
    return null;
  }

  @override
  String get providerName => _providerName;

  @override
  String get providerId => _providerId;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> isAuthenticated() async => authenticated;

  @override
  Future<void> authenticate() async {
    authenticated = true;
  }

  @override
  Future<void> signOut() async {
    authenticated = false;
  }

  @override
  Future<String?> getUserEmail() async => 'tester@example.com';

  /// When set, every upload of a file with this name fails.
  String? failUploadsNamed;

  /// When set, every upload of a file with this name lands and then fails the
  /// way a real provider reports a lost response: [TimeoutException] wrapped
  /// in a [CloudStorageException], never bare.
  String? loseResponseForUploadsNamed;

  /// When set, the next upload of the named file is at once replaced by
  /// these bytes, as if another device wrote it just after.
  (String, Uint8List)? afterNextUpload;

  @override
  Future<UploadResult> uploadFile(
    Uint8List data,
    String filename, {
    String? folderId,
  }) async {
    operationLog.add('upload:$filename');
    uploadAttempts++;
    if (hangOperations) return _hang<UploadResult>();
    if (failUploads || filename == failUploadsNamed) {
      throw uploadException ??
          const CloudStorageException('upload failed (test)');
    }
    _files[filename] = _FakeFile(data, DateTime.now());
    // Another device's write landing right after this one.
    final after = afterNextUpload;
    if (after != null && after.$1 == filename) {
      afterNextUpload = null;
      _files[filename] = _FakeFile(after.$2, DateTime.now());
    }
    if (timeoutUploadsAfterWrite) {
      throw TimeoutException('upload timed out (test)');
    }
    if (filename == loseResponseForUploadsNamed) {
      throw CloudStorageException(
        'Upload failed (test)',
        TimeoutException('upload timed out (test)'),
      );
    }
    return UploadResult(
      fileId: filename,
      uploadTime: _files[filename]!.modified,
    );
  }

  @override
  Future<Uint8List> downloadFile(String fileId) async {
    if (hangOperations || hangDownloads) return _hang<Uint8List>();
    if (failDownloads) {
      throw readException ??
          const CloudStorageException('download failed (test)');
    }
    if (failDownloadsWhere?.call(fileId) ?? false) throw downloadFailure;
    final f = _files[fileId];
    if (f == null) {
      throw CloudStorageException('File not found: $fileId');
    }
    return f.data;
  }

  @override
  Future<CloudFileInfo?> getFileInfo(String fileId) async {
    final f = _files[fileId];
    if (f == null) return null;
    return CloudFileInfo(
      id: fileId,
      name: fileId,
      modifiedTime: f.modified,
      sizeBytes: f.data.length,
    );
  }

  @override
  Future<List<CloudFileInfo>> listFiles({
    String? folderId,
    String? namePattern,
  }) async {
    operationLog.add('list');
    if (hangOperations) return _hang<List<CloudFileInfo>>();
    if (failLists) {
      throw readException ?? const CloudStorageException('list failed (test)');
    }
    return _files.entries
        .where((e) => namePattern == null || e.key.contains(namePattern))
        .map(
          (e) => CloudFileInfo(
            id: e.key,
            name: e.key,
            modifiedTime: e.value.modified,
            sizeBytes: omitListedSizes ? null : e.value.data.length,
          ),
        )
        .toList();
  }

  @override
  Future<void> deleteFile(String fileId) async {
    operationLog.add('delete:$fileId');
    if (hangOperations) return _hang<void>();
    if (failDeletes) {
      throw const CloudStorageException('delete failed (test)');
    }
    _files.remove(fileId);
  }

  @override
  Future<bool> fileExists(String fileId) async => _files.containsKey(fileId);

  @override
  Future<String> createFolder(
    String folderName, {
    String? parentFolderId,
  }) async => 'fake-folder';

  @override
  Future<String> getOrCreateSyncFolder() async => 'fake-sync-folder';
}

class _FakeFile {
  final Uint8List data;
  final DateTime modified;
  _FakeFile(this.data, this.modified);
}
