import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/sync/changeset_log/base_parse_client.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/test_database.dart';

/// Records the size of every batch the merge receives.
class _RecordingSerializer extends SyncDataSerializer {
  final List<int> seriesBatches = [];

  @override
  Future<void> noteIncomingRows(
    String entityType,
    List<Map<String, dynamic>> records,
  ) {
    if (entityType == 'diveProfileSeries') seriesBatches.add(records.length);
    return super.noteIncomingRows(entityType, records);
  }
}

/// Issue #5971: pass 3 merges each worker batch as it arrives. Collecting
/// rows across worker batches up to 500 rebuilt, on the UI isolate, the very
/// batch of hundreds of large series rows the worker's byte bound exists to
/// prevent.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    tmp = Directory.systemTemp.createTempSync('base_batch_bound');
  });
  tearDown(() async {
    tmp.deleteSync(recursive: true);
    await tearDownTestDatabase();
  });

  test('no merge batch is larger than one byte-bounded worker batch', () async {
    // 40 rows of about 2 KB: one batch by the 500-row count alone. They are
    // not valid series, which the merge skips; only the batch sizes matter.
    final blob = 'A' * 2000;
    final file = File(p.join(tmp.path, 'base.json'))
      ..writeAsStringSync(
        jsonEncode({
          'version': 1,
          'exportedAt': 1,
          'deviceId': 'peer',
          'deletions': <String, dynamic>{},
          'data': {
            'diveProfileSeries': [
              for (var i = 0; i < 40; i++)
                {'id': 's$i', 'diveId': 'd$i', 'samples': blob},
            ],
          },
        }),
      );
    final serializer = _RecordingSerializer();
    final service =
        SyncService(syncRepository: SyncRepository(), serializer: serializer)
          ..baseParseClientSpawn = (path, {gzipped = false}) =>
              BaseParseClient.spawn(
                path,
                gzipped: gzipped,
                // Four ~2 KB rows fit in this bound; a fifth would not.
                batchBytes: 10000,
              );

    await service.debugApplyBaseFile(file.path);

    expect(serializer.seriesBatches, isNotEmpty);
    expect(serializer.seriesBatches.fold<int>(0, (a, b) => a + b), 40);
    expect(serializer.seriesBatches.every((n) => n <= 4), isTrue);
  });

  test('the inline fallback bounds its merge batches by bytes too', () async {
    // Three rows of about 1.5 MB: one batch by the 500-row count alone,
    // but two fit in the 4 MB bound and a third would not.
    final blob = 'A' * 1500000;
    final file = File(p.join(tmp.path, 'base.json'))
      ..writeAsStringSync(
        jsonEncode({
          'version': 1,
          'exportedAt': 1,
          'deviceId': 'peer',
          'deletions': <String, dynamic>{},
          'data': {
            'diveProfileSeries': [
              for (var i = 0; i < 3; i++)
                {'id': 's$i', 'diveId': 'd$i', 'samples': blob},
            ],
          },
        }),
      );
    final serializer = _RecordingSerializer();
    final service =
        SyncService(syncRepository: SyncRepository(), serializer: serializer)
          // The worker fails to start, so the apply falls back to inline.
          ..baseParseClientSpawn = (path, {gzipped = false}) =>
              Future.error(StateError('no worker'));

    await service.debugApplyBaseFile(file.path);

    expect(serializer.seriesBatches, [2, 1]);
  });
}
