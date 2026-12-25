import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/store_write_seal.dart';
import 'package:submersion/core/services/cloud_storage/webdav/chunked_upload.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_client.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_config.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_credentials_store.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_errors.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';

typedef WebDavClientFactory = WebDavClient Function(WebDavConfig config);

/// WebDAV implementation of [CloudStorageProvider], for any WebDAV server.
///
/// - fileId is the path relative to the DAV root (`Submersion/x.json`); the
///   sync folder is the configured folder.
/// - authenticate() is a live read and write probe of the stored config.
/// - getUserEmail() returns the account label `<user> @ <host>`.
class WebDavStorageProvider
    with CloudStorageProviderMixin
    implements CloudStorageProvider, FolderLookup {
  static final _log = LoggerService.forClass(WebDavStorageProvider);

  static const String probeObjectName = '.submersion-probe';

  static final Random _random = Random();

  /// The probe object's per-run name part: a time and a random number.
  @visibleForTesting
  static String probeSuffix() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(0x100000000)}';

  WebDavStorageProvider({
    WebDavCredentialsStore? store,
    WebDavClientFactory? clientFactory,
  }) : _store = store ?? WebDavCredentialsStore(),
       _clientFactory = clientFactory ?? WebDavClient.new;

  final WebDavCredentialsStore _store;
  final WebDavClientFactory _clientFactory;

  WebDavConfig? _cachedConfig;
  WebDavClient? _client;
  int _generation = 0;

  @override
  String get providerName => 'WebDAV';

  @override
  String get providerId => 'webdav';

  @override
  Future<bool> isAvailable() async => true;

  /// Presence only, no network (UI rebuild paths call this). Keychain
  /// failures propagate, as for S3: a locked keychain is not "unset".
  @override
  Future<bool> isAuthenticated() async => (await _loadConfig()) != null;

  Future<WebDavConfig?> loadConfig() => _loadConfig();

  Future<void> saveConfig(WebDavConfig config) async {
    await _store.save(config);
    _invalidate();
  }

  @override
  Future<void> authenticate() async {
    final config = await _loadConfig();
    if (config == null) {
      throw WebDavException(
        'WebDAV is not configured. Open the WebDAV settings and enter your server details.',
        code: WebDavErrorCode.invalidConfig,
      );
    }
    final client = _clientFactory(config);
    try {
      await probe(client, config.folder);
    } finally {
      client.close();
    }
    _log.info('WebDAV probe succeeded for ${config.host}');
  }

  /// Validates unsaved [config] with the same probe as [authenticate] and
  /// returns it. Saves nothing.
  Future<WebDavConfig> testConnection(WebDavConfig config) async {
    final error = config.validate();
    if (error != null) {
      throw WebDavException(error, code: WebDavErrorCode.invalidConfig);
    }
    final client = _clientFactory(config);
    lastProbeFailedOnWrite = false;
    try {
      await probe(
        client,
        config.folder,
        onStep: (write) => lastProbeFailedOnWrite = write,
      );
    } finally {
      client.close();
    }
    return config;
  }

  /// Whether the last connection test failed on a write rather than a read,
  /// for a browser's diagnosis of the failure (issue #4121).
  bool lastProbeFailedOnWrite = false;

  /// The DAV root exists and is a collection; the folder can be created;
  /// a small file round-trips and is removed. A view-only browser checks
  /// the root alone, since the rest writes (issue #4165).
  ///
  /// [onStep] is told before each step whether it writes, so a caller can
  /// say which kind of step a failure came from.
  static Future<void> probe(
    WebDavClient client,
    String folder, {
    void Function(bool write)? onStep,
  }) async {
    onStep?.call(false);
    final root = await client.stat('');
    if (root == null || !root.isCollection) {
      throw WebDavException(
        'No WebDAV folder at this address. Check the address.',
        code: WebDavErrorCode.notFound,
      );
    }
    if (ViewOnlyMode.instance.isActive) return;
    onStep?.call(true);
    await client.ensureCollection(folder);
    // A name of its own, so a probe never overwrites or deletes a file the
    // user keeps there, nor one another device's probe is using right now.
    final probePath = '$folder/$probeObjectName-${probeSuffix()}';
    try {
      await client.putBytes(
        probePath,
        Uint8List.fromList(utf8.encode('probe')),
      );
      onStep?.call(false);
      final back = await client.getBytes(probePath);
      if (utf8.decode(back, allowMalformed: true) != 'probe') {
        throw WebDavException(
          'The server returned different bytes for the test file.',
          code: WebDavErrorCode.unexpected,
        );
      }
    } finally {
      // Not a step of its own: a failure here is swallowed below, so it is
      // never the failure the caller hears about.
      try {
        await client.delete(probePath);
      } on WebDavException {
        // Best effort; the original failure is the one to report.
      }
    }
  }

  @override
  Future<void> signOut() async {
    await _store.clear();
    _invalidate();
  }

  /// Drops the cached config and client, for when the stored config was
  /// changed or removed by someone other than this provider.
  void forgetCachedConfig() => _invalidate();

  @override
  Future<String?> getUserEmail() async => (await _loadConfig())?.displayLabel;

  String _pathIn(String? folderId, WebDavConfig config, String filename) =>
      '${folderId ?? config.folder}/$filename';

  @override
  Future<UploadResult> uploadFile(
    Uint8List data,
    String filename, {
    String? folderId,
  }) async {
    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.sync);
    ensureStoreWritable();

    final session = await _requireSession();
    final path = _pathIn(folderId, session.config, filename);
    await session.client.putBytes(path, data);
    return UploadResult(fileId: path, uploadTime: DateTime.now().toUtc());
  }

  @override
  Future<Uint8List> downloadFile(String fileId) async {
    final session = await _requireSession();
    return session.client.getBytes(fileId);
  }

  @override
  Future<UploadResult> uploadFileFromPath(
    String sourcePath,
    String filename, {
    String? folderId,
  }) async {
    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.sync);
    ensureStoreWritable();

    final session = await _requireSession();
    final path = _pathIn(folderId, session.config, filename);
    final source = File(sourcePath);
    final length = await source.length();
    var done = false;
    if (ChunkedUpload.appliesTo(session.client, length)) {
      done = await ChunkedUpload(session.client).upload(path, source);
    }
    if (!done) await session.client.putFile(path, source);
    return UploadResult(fileId: path, uploadTime: DateTime.now().toUtc());
  }

  @override
  Future<void> downloadToFile(String fileId, String destinationPath) async {
    final session = await _requireSession();
    await session.client.getToFile(fileId, File(destinationPath));
  }

  @override
  Future<CloudFileInfo?> getFileInfo(String fileId) async {
    final session = await _requireSession();
    final entry = await session.client.stat(fileId);
    if (entry == null || entry.isCollection) return null;
    return _toInfo(entry);
  }

  @override
  Future<List<CloudFileInfo>> listFiles({
    String? folderId,
    String? namePattern,
  }) async {
    final session = await _requireSession();
    final List<WebDavEntry> children;
    try {
      children = await session.client.listChildren(
        folderId ?? session.config.folder,
      );
    } on WebDavException catch (e) {
      if (e.code == WebDavErrorCode.notFound) return const [];
      rethrow;
    }
    return children
        .where((e) => !e.isCollection)
        .where((e) => namePattern == null || e.name.contains(namePattern))
        .map(_toInfo)
        .toList();
  }

  @override
  Future<void> deleteFile(String fileId) async {
    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.sync);
    ensureStoreWritable();

    final session = await _requireSession();
    await session.client.delete(fileId);
  }

  @override
  Future<bool> fileExists(String fileId) async =>
      (await getFileInfo(fileId)) != null;

  @override
  Future<String> createFolder(
    String folderName, {
    String? parentFolderId,
  }) async {
    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.sync);
    ensureStoreWritable();

    final session = await _requireSession();
    final path = '${parentFolderId ?? session.config.folder}/$folderName';
    await session.client.ensureCollection(path);
    return path;
  }

  @override
  Future<String?> findFolder(
    String folderName, {
    String? parentFolderId,
  }) async {
    final session = await _requireSession();
    final path = '${parentFolderId ?? session.config.folder}/$folderName';
    final entry = await session.client.stat(path);
    return entry != null && entry.isCollection ? path : null;
  }

  @override
  Future<String> getOrCreateSyncFolder() async {
    final session = await _requireSession();
    // A view-only browser only looks (issue #4165).
    if (!ViewOnlyMode.instance.isActive) {
      await session.client.ensureCollection(session.config.folder);
    }
    return session.config.folder;
  }

  CloudFileInfo _toInfo(WebDavEntry e) => CloudFileInfo(
    id: e.path,
    name: e.name,
    modifiedTime: e.lastModified,
    sizeBytes: e.sizeBytes,
  );

  Future<WebDavConfig?> _loadConfig() async {
    final cached = _cachedConfig;
    if (cached != null) return cached;
    final generation = _generation;
    final loaded = await _store.load();
    if (generation != _generation) return _cachedConfig;
    return _cachedConfig = loaded;
  }

  Future<({WebDavConfig config, WebDavClient client})> _requireSession() async {
    while (true) {
      final generation = _generation;
      final config = await _loadConfig();
      if (config == null) {
        throw WebDavException(
          'WebDAV is not configured',
          code: WebDavErrorCode.invalidConfig,
        );
      }
      if (generation != _generation) continue;
      return (config: config, client: _client ??= _clientFactory(config));
    }
  }

  void _invalidate() {
    _generation++;
    _client?.close();
    _client = null;
    _cachedConfig = null;
  }
}
