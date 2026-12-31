import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/scanned_ranges.dart';
import 'package:submersion/features/species_id/domain/services/video_tracker.dart';

/// The video scans this device started and has not finished, which carry
/// on after a restart (issue #5334).
void main() {
  late AppDatabase db;
  late MediaIdentificationRepository repo;
  final since = DateTime.utc(2026, 12, 4);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    repo = MediaIdentificationRepository(database: db);
  });
  tearDown(() => db.close());

  Future<void> store(
    String mediaId, {
    bool video = true,
    int? durationMs = 60000,
    int scannedToMs = 20000,
    String? by = 'dev-a',
    DateTime? at,
  }) => repo.storeRun(
    MediaIdentificationRun(
      mediaId: mediaId,
      packVersion: '2026.11.1',
      detectorId: video ? videoRunDetectorId('d1') : 'd1',
      classifierId: 'clf',
      analysedAt: at ?? since.add(const Duration(hours: 1)),
      imageWidth: 1920,
      imageHeight: 1080,
      detectionCount: 0,
      scannedMs: scannedToMs,
      videoDurationMs: video ? durationMs : null,
      scannedRanges: video ? ScannedRanges.prefix(scannedToMs) : null,
      analysedBy: by,
    ),
    insert: const [],
    deleteIds: const [],
  );

  Future<List<String>> unfinished({String? deviceId = 'dev-a'}) =>
      repo.unfinishedVideoMediaIds(deviceId: deviceId, since: since);

  test(
    'a video scanned part-way here since the cutoff is unfinished',
    () async {
      await store('v1');
      expect(await unfinished(), ['v1']);
    },
  );

  test('a video scanned to the end is not', () async {
    await store('v1', scannedToMs: 60000);
    expect(await unfinished(), isEmpty);
  });

  test('a video stopped before its length was known is unfinished', () async {
    await store('v1', durationMs: null, scannedToMs: 0);
    expect(await unfinished(), ['v1']);
  });

  test('a scan another device made is not carried on here', () async {
    await store('v1', by: 'dev-b');
    expect(await unfinished(), isEmpty);
  });

  test('a scan with no maker recorded counts as made here', () async {
    await store('v1', by: null);
    expect(await unfinished(), ['v1']);
  });

  test('a scan last worked on before the cutoff is left alone', () async {
    await store('v1', at: since.subtract(const Duration(minutes: 1)));
    expect(await unfinished(), isEmpty);
  });

  test('a photo run is never a video scan', () async {
    await store('p1', video: false);
    expect(await unfinished(), isEmpty);
  });

  test('the oldest scan comes first', () async {
    await store('v2', at: since.add(const Duration(hours: 2)));
    await store('v1', at: since.add(const Duration(hours: 1)));
    expect(await unfinished(), ['v1', 'v2']);
  });

  test('with no device id, only scans with no maker recorded', () async {
    await store('v1');
    await store('v2', by: null);
    expect(await unfinished(deviceId: null), ['v2']);
  });
}
