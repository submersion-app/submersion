import 'package:submersion/core/services/cloud_storage/dropbox/dropbox_api_client.dart';
import 'package:submersion/core/services/media_store/dropbox_media_object_store.dart';

import '../../../helpers/fake_dropbox_server.dart';
import 'resumable_download_contract.dart';

void main() {
  runResumableDownloadContract('DropboxMediaObjectStore', (chunk) async {
    final server = FakeDropboxServer();
    return ResumeHarness(
      store: DropboxMediaObjectStore(
        client: DropboxApiClient(
          getAccessToken: () async => server.bearerToken,
          onAccessTokenRejected: () {},
          httpClient: server.client,
        ),
        chunkSizeBytes: chunk,
      ),
      captured: server.captured,
      setIgnoresRange: (ignores) => server.ignoresRange = ignores,
    );
  });
}
