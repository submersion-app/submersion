import 'package:submersion/core/services/cloud_storage/s3/s3_api_client.dart';
import 'package:submersion/core/services/cloud_storage/s3/s3_config.dart';
import 'package:submersion/core/services/media_store/s3_media_object_store.dart';

import '../../../helpers/fake_s3_server.dart';
import 'resumable_download_contract.dart';

void main() {
  runResumableDownloadContract('S3MediaObjectStore', (chunk) async {
    final server = FakeS3Server();
    final config = S3Config(
      endpoint: 'http://localhost:9000',
      bucket: 'test-bucket',
      prefix: 'submersion-media/',
      accessKeyId: 'AKIA_TEST',
      secretAccessKey: 'secret',
    );
    return ResumeHarness(
      store: S3MediaObjectStore(
        client: S3ApiClient(
          config,
          httpClient: server.client,
          retryDelay: const Duration(milliseconds: 1),
        ),
        keyPrefix: config.prefix,
        downloadChunkBytes: chunk,
      ),
      captured: server.captured,
      setIgnoresRange: (ignores) => server.ignoresRange = ignores,
    );
  });
}
