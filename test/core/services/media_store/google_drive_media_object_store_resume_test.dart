import 'package:submersion/core/services/media_store/google_drive_media_object_store.dart';

import '../../../helpers/fake_drive_server.dart';
import 'resumable_download_contract.dart';

void main() {
  runResumableDownloadContract('GoogleDriveMediaObjectStore', (chunk) async {
    final server = FakeDriveServer();
    return ResumeHarness(
      store: GoogleDriveMediaObjectStore.withClient(
        server.client,
        chunkSizeBytes: chunk,
        apiBase: 'https://fake.googleapis.test',
      ),
      captured: server.captured,
      setIgnoresRange: (ignores) => server.ignoresRange = ignores,
    );
  });
}
