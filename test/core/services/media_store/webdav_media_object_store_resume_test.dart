import 'package:submersion/core/services/cloud_storage/webdav/webdav_client.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_config.dart';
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
}
