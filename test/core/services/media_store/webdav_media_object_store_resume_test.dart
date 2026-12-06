import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/services/cloud_storage/webdav/webdav_client.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_config.dart';
import 'package:submersion/core/services/media_store/resumable_download.dart';
import 'package:submersion/core/services/media_store/webdav_media_object_store.dart';

import '../../../helpers/fake_webdav_server.dart';
import 'resumable_download_contract.dart';

void main() {
  runResumableDownloadContract('WebDavMediaObjectStore', (chunk) async {
    final server = FakeWebDavServer()..honorsRange = true;
    return ResumeHarness(
      store: WebDavMediaObjectStore(
        client: WebDavClient(
          WebDavConfig(
            serverUrl: 'https://dav.test/dav',
            username: 'alice',
            password: 'secret',
            folder: kDefaultWebDavMediaFolder,
          ),
          httpClient: server.client,
          backoff: (_) => Duration.zero,
        ),
        downloadChunkBytes: chunk,
      ),
      captured: server.captured,
      setIgnoresRange: (ignores) => server.honorsRange = !ignores,
    );
  });

  test('a cancel holds when a server that ignores Range sends it whole '
      '(#5443)', () async {
    final server = FakeWebDavServer()..honorsRange = false;
    final store = WebDavMediaObjectStore(
      client: WebDavClient(
        WebDavConfig(
          serverUrl: 'https://dav.test/dav',
          username: 'alice',
          password: 'secret',
          folder: kDefaultWebDavMediaFolder,
        ),
        httpClient: server.client,
        backoff: (_) => Duration.zero,
      ),
      downloadChunkBytes: 1024,
    );
    final tmp = await Directory.systemTemp.createTemp('webdav_cancel');
    addTearDown(() => tmp.delete(recursive: true));
    final src = File(p.join(tmp.path, 'src'))
      ..writeAsBytesSync(Uint8List(4096));
    await store.putFile('smv1/objects/ab/v.mp4', src, contentType: 'video/mp4');
    server.captured.clear();
    var asked = 0;

    await expectLater(
      store.getFileFrom(
        'smv1/objects/ab/v.mp4',
        File(p.join(tmp.path, 'partial')),
        isCancelled: () => ++asked > 1,
      ),
      throwsA(isA<DownloadCancelled>()),
    );

    final wholeGets = server.captured.where(
      (r) =>
          r.method == 'GET' &&
          (r.headers['Range'] ?? r.headers['range']) == null,
    );
    expect(wholeGets, isEmpty);
  });
}
