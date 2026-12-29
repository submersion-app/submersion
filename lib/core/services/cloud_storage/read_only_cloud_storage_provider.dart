import 'dart:typed_data';

import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/store_write_seal.dart';

/// The diver's store as a view-only browser sees it (issue #4165): reading
/// passes through, and every change throws [StoreIsReadOnly].
///
/// It goes outermost, around the encrypting wrapper. It is not a
/// `DeferredWriteProvider` or a `HistoryResettable`, since both are ways to
/// write.
class ReadOnlyCloudStorageProvider implements CloudStorageProvider {
  const ReadOnlyCloudStorageProvider(this._inner);

  final CloudStorageProvider _inner;

  static Never _refuse() => throw const StoreIsReadOnly();

  @override
  String get providerName => _inner.providerName;

  @override
  String get providerId => _inner.providerId;

  @override
  Future<bool> isAvailable() => _inner.isAvailable();

  @override
  Future<bool> isAuthenticated() => _inner.isAuthenticated();

  @override
  Future<void> authenticate() => _inner.authenticate();

  @override
  Future<void> signOut() => _inner.signOut();

  @override
  Future<String?> getUserEmail() => _inner.getUserEmail();

  @override
  Future<Uint8List> downloadFile(String fileId) => _inner.downloadFile(fileId);

  @override
  Future<void> downloadToFile(String fileId, String destinationPath) =>
      _inner.downloadToFile(fileId, destinationPath);

  @override
  Future<CloudFileInfo?> getFileInfo(String fileId) =>
      _inner.getFileInfo(fileId);

  @override
  Future<List<CloudFileInfo>> listFiles({
    String? folderId,
    String? namePattern,
  }) => _inner.listFiles(folderId: folderId, namePattern: namePattern);

  @override
  Future<bool> fileExists(String fileId) => _inner.fileExists(fileId);

  /// Only looks: the stores that would make the folder do not while the
  /// browser is view only.
  @override
  Future<String> getOrCreateSyncFolder() => _inner.getOrCreateSyncFolder();

  @override
  Future<UploadResult> uploadFile(
    Uint8List data,
    String filename, {
    String? folderId,
  }) async => _refuse();

  @override
  Future<UploadResult> uploadFileFromPath(
    String sourcePath,
    String filename, {
    String? folderId,
  }) async => _refuse();

  @override
  Future<void> deleteFile(String fileId) async => _refuse();

  @override
  Future<String> createFolder(
    String folderName, {
    String? parentFolderId,
  }) async => _refuse();
}
