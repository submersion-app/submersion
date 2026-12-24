import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/dropbox_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/google_drive_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/icloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/read_only_cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/s3/s3_api_client.dart';
import 'package:submersion/core/services/cloud_storage/s3/s3_config.dart';
import 'package:submersion/core/services/cloud_storage/s3_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/store_write_seal.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_client.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_config.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_credentials_store.dart';
import 'package:submersion/core/services/cloud_storage/webdav_storage_provider.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';

import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/fake_webdav_server.dart';
import '../../../helpers/global_test_defaults.dart';
import '../../../support/fake_keychain_storage.dart';

final _refused = throwsA(isA<StoreIsReadOnly>());

/// [makesFolders] is false for a store whose createFolder only builds a path.
Future<void> _expectWritesRefused(
  CloudStorageProvider provider, {
  bool makesFolders = true,
}) async {
  await expectLater(provider.uploadFile(Uint8List(1), 'f.json'), _refused);
  await expectLater(provider.uploadFileFromPath('nowhere', 'f.json'), _refused);
  await expectLater(provider.deleteFile('f.json'), _refused);
  if (makesFolders) {
    await expectLater(provider.createFolder('Backups'), _refused);
  }
}

/// An S3 whose key may only list and read.
class _ReadOnlyS3 extends Fake implements S3ApiClient {
  _ReadOnlyS3(this.listing, {this.mayRead = true});

  final List<S3ObjectInfo> listing;
  final bool mayRead;
  final calls = <String>[];

  @override
  Future<List<S3ObjectInfo>> listObjects({
    String prefix = '',
    int? maxKeys,
  }) async {
    calls.add('list');
    return listing;
  }

  @override
  Future<({Uint8List bytes, int totalLength})> getObjectRange(
    String key, {
    required int start,
    required int endInclusive,
  }) async {
    calls.add('get:$key');
    if (!mayRead) throw const CloudAccessRefusedException('AccessDenied');
    return (bytes: Uint8List(1), totalLength: 10);
  }

  @override
  void close() {}
}

/// Issue #4165: a view-only browser never writes to the diver's store.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => ViewOnlyMode.instance.debugActive = true);
  tearDown(applyGlobalTestDefaults);

  group('each store refuses writes by itself', () {
    // Before reading credentials or opening a connection.
    test('S3', () => _expectWritesRefused(S3StorageProvider()));
    test('WebDAV', () => _expectWritesRefused(WebDavStorageProvider()));
    test('iCloud', () => _expectWritesRefused(ICloudStorageProvider()));
    test(
      'Google Drive',
      () => _expectWritesRefused(GoogleDriveStorageProvider()),
    );
    test(
      'Dropbox',
      () => _expectWritesRefused(DropboxStorageProvider(), makesFolders: false),
    );
  });

  test('the wrapper refuses writes and passes reads through', () async {
    final store = FakeCloudStorageProvider();
    final up = await store.uploadFile(Uint8List.fromList([7]), 'a.json');
    final before = store.uploadAttempts;
    final wrapped = ReadOnlyCloudStorageProvider(store);

    await _expectWritesRefused(wrapped);
    expect(store.uploadAttempts, before);

    expect(await wrapped.downloadFile(up.fileId), [7]);
    expect((await wrapped.listFiles()).single.name, 'a.json');
    expect(await wrapped.fileExists(up.fileId), isTrue);
    expect((await wrapped.getFileInfo(up.fileId))!.name, 'a.json');
    expect(wrapped.providerId, store.providerId);
    expect(wrapped.providerName, store.providerName);
    expect(await wrapped.getUserEmail(), await store.getUserEmail());

    final dir = await Directory.systemTemp.createTemp('view_only_store');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'a.json'));
    await wrapped.downloadToFile(up.fileId, file.path);
    expect(await file.readAsBytes(), [7]);

    store.available = false;
    expect(await wrapped.isAvailable(), isFalse);
    await wrapped.signOut();
    expect(store.authenticated, isFalse);
    await wrapped.authenticate();
    expect(store.authenticated, isTrue);
  });

  group('WebDAV', () {
    late FakeWebDavServer server;
    late WebDavStorageProvider provider;
    final config = WebDavConfig(
      serverUrl: 'https://dav.test/dav',
      username: 'alice',
      password: 'secret',
    );

    setUp(() async {
      server = FakeWebDavServer();
      provider = WebDavStorageProvider(
        store: WebDavCredentialsStore(storage: InMemoryKeychain()),
        clientFactory: (c) => WebDavClient(
          c,
          httpClient: server.client,
          backoff: (_) => Duration.zero,
        ),
      );
      await provider.saveConfig(config);
    });

    void expectOnlyReads() => expect(
      server.captured.map((r) => r.method).toSet(),
      {'PROPFIND'},
      reason: 'no PUT, MKCOL or DELETE',
    );

    test('checking the connection only reads', () async {
      await provider.testConnection(config);
      await provider.authenticate();
      expectOnlyReads();
      expect(server.collections, isNot(contains('/dav/Submersion')));
    });

    test('finding the sync folder does not create it', () async {
      final folder = await provider.getOrCreateSyncFolder();
      expect(await provider.listFiles(folderId: folder), isEmpty);
      expect(server.collections, isNot(contains('/dav/Submersion')));
      if (server.captured.isNotEmpty) expectOnlyReads();
    });
  });

  group('S3', () {
    final config = S3Config(
      endpoint: 'https://s3.test',
      region: 'us-east-1',
      bucket: 'b',
      accessKeyId: 'k',
      secretAccessKey: 's',
    );
    final file = S3ObjectInfo(
      key: 'submersion/a',
      lastModified: DateTime.utc(2026),
      size: 10,
    );

    Future<_ReadOnlyS3> check(_ReadOnlyS3 client) async {
      await S3StorageProvider(
        apiClientFactory: (_, {onRegionCorrected}) => client,
      ).testConnection(config);
      return client;
    }

    test('checking the connection lists and reads one file', () async {
      final client = await check(_ReadOnlyS3([file]));
      expect(client.calls, ['list', 'get:submersion/a']);
    });

    test('an empty store is not an error', () async {
      final client = await check(_ReadOnlyS3([]));
      expect(client.calls, ['list']);
    });

    test('a key that lists but cannot read fails the check', () async {
      await expectLater(
        check(_ReadOnlyS3([file], mayRead: false)),
        throwsA(isA<CloudAccessRefusedException>()),
      );
    });
  });

  group('Google Drive', () {
    ({GoogleDriveStorageProvider provider, List<http.Request> sent}) driveWith(
      List<Map<String, String>> Function() folders,
    ) {
      final sent = <http.Request>[];
      final client = MockClient((request) async {
        sent.add(request);
        final q = request.url.queryParameters['q'] ?? '';
        return http.Response(
          jsonEncode({
            'files': q.contains('mimeType') ? folders() : <Object>[],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final provider = GoogleDriveStorageProvider()
        ..debugSetDriveApi(drive.DriveApi(client));
      return (provider: provider, sent: sent);
    }

    test(
      'finding the sync folder creates none, and finds a later one',
      () async {
        var folders = <Map<String, String>>[];
        final (:provider, :sent) = driveWith(() => folders);

        final missing = await provider.getOrCreateSyncFolder();
        expect(await provider.listFiles(folderId: missing), isEmpty);
        expect(await provider.listFiles(), isEmpty);
        expect(sent.map((r) => r.method).toSet(), {'GET'});

        folders = [
          {'id': 'sync', 'name': 'Submersion Sync'},
        ];
        expect(await provider.getOrCreateSyncFolder(), 'sync');
        expect(sent.map((r) => r.method).toSet(), {'GET'});
      },
    );
  });

  test('every store method demo mode seals is sealed here too', () {
    final dir = Directory('lib/core/services/cloud_storage');
    final missing = <String>[];
    for (final file in dir.listSync().whereType<File>()) {
      if (!file.path.endsWith('_storage_provider.dart')) continue;
      final source = file.readAsStringSync();
      final demo = 'ensureNotDemo(DemoSealedFeature.sync)'
          .allMatches(source)
          .length;
      final here = 'ensureStoreWritable()'.allMatches(source).length;
      if (demo != here) missing.add('${file.path}: $here of $demo');
    }
    expect(missing, isEmpty);
  });
}
