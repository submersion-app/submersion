import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/data/services/redundant_file_source_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/codecs/tank_pressure_series_codec.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_database.dart';

/// Issue #4574: file sources that only repeat a downloaded recording.
void main() {
  late AppDatabase db;
  late QualityFindingsRepository findings;
  late RedundantFileSourceService service;

  final baseTime = DateTime.utc(2026, 5, 7, 14, 6).millisecondsSinceEpoch;

  Future<void> insertDive(String id) => db
      .into(db.dives)
      .insert(
        DivesCompanion(
          id: Value(id),
          diveDateTime: Value(baseTime),
          createdAt: Value(baseTime),
          updatedAt: Value(baseTime),
        ),
      );

  Future<void> insertSource(
    String id, {
    String diveId = 'dive-1',
    bool isPrimary = false,
    bool raw = false,
    String? model = 'Perdix',
    String? serial,
    String? computerId,
    int createdDay = 1,
    String? fileFormat = 'uddf',
    String? sourceFormat,
  }) => db
      .into(db.diveDataSources)
      .insert(
        DiveDataSourcesCompanion(
          id: Value(id),
          diveId: Value(diveId),
          isPrimary: Value(isPrimary),
          computerModel: Value(model),
          computerSerial: Value(serial),
          computerId: Value(computerId),
          sourceFileFormat: Value(raw ? null : fileFormat),
          sourceFormat: Value(sourceFormat),
          rawData: Value(raw ? Uint8List.fromList([1, 2, 3]) : null),
          importedAt: Value(DateTime.utc(2026, 1, createdDay)),
          createdAt: Value(DateTime.utc(2026, 1, createdDay)),
        ),
      );

  Future<void> insertProfile(String sourceId, {String diveId = 'dive-1'}) =>
      ProfileSeriesRepository().insertSeries(
        diveId: diveId,
        sourceId: sourceId,
        isPrimary: true,
        samples: const [ProfileSample(timestamp: 0, depth: 10.0)],
        now: 1000,
      );

  Future<QualityFinding> seedFinding(
    String sourceId, {
    String diveId = 'dive-1',
  }) async {
    final f = QualityFinding(
      id: qualityFindingId(
        diveId: diveId,
        detectorId: 'source_conflict',
        discriminator: 'duration:$sourceId',
      ),
      diveId: diveId,
      detectorId: 'source_conflict',
      detectorVersion: 3,
      category: QualityCategory.source,
      severity: QualitySeverity.info,
      status: QualityStatus.open,
      params: {
        'sourceId': sourceId,
        'primarySeconds': 2880,
        'sourceSeconds': 480,
      },
      createdAt: DateTime.utc(2026, 7, 17),
      updatedAt: DateTime.utc(2026, 7, 17),
    );
    await findings.applyScanResults(
      scopeDiveIds: {diveId},
      ranDetectorIds: {'source_conflict'},
      produced: [f],
    );
    return f;
  }

  Future<Set<String>> sourceIds() async => {
    for (final r in await db.select(db.diveDataSources).get()) r.id,
  };

  setUp(() async {
    db = await setUpTestDatabase();
    QualityScanScheduler.enabled = false;
    findings = QualityFindingsRepository();
    service = RedundantFileSourceService(findings: findings);
    await insertDive('dive-1');
  });

  tearDown(() {
    applyGlobalTestDefaults();
    return tearDownTestDatabase();
  });

  Future<List<RedundantFileSource>> preview(List<QualityFinding> fs) =>
      service.previewAll(RedundantFileSourceService.candidatesIn(fs));

  test('a file source beside a download of the same computer is removed, '
      'its serial carried over, and Undo restores it', () async {
    await insertSource('dl', isPrimary: true, raw: true);
    await insertProfile('dl');
    await insertSource('file', serial: '12345678', model: 'perdix ');
    final f = await seedFinding('file');

    final found = await preview([f]);
    expect(found.single.sourceId, 'file');
    expect(found.single.keptSourceId, 'dl');
    expect(found.single.serialToCarry, '12345678');

    final result = await service.removeAll(found);
    expect(result.removed, 1);
    expect(await sourceIds(), {'dl'});
    final kept = await (db.select(
      db.diveDataSources,
    )..where((t) => t.id.equals('dl'))).getSingle();
    expect(kept.computerSerial, '12345678');
    expect(
      (await findings.getFindings(diveId: 'dive-1')).single.status,
      QualityStatus.resolved,
    );

    expect(await undoChangeLogOperation(result.operationId!), isTrue);
    expect(await sourceIds(), {'dl', 'file'});
  });

  test('a file source with a profile of its own stays', () async {
    await insertSource('dl', isPrimary: true, raw: true);
    await insertProfile('dl');
    await insertSource('file');
    await insertProfile('file');
    expect(await preview([await seedFinding('file')]), isEmpty);
  });

  test('a file source owning a cylinder or pressure series stays', () async {
    await insertSource('dl', isPrimary: true, raw: true);
    await insertProfile('dl');
    await insertSource('file');
    await db
        .into(db.diveTanks)
        .insert(
          const DiveTanksCompanion(
            id: Value('tank-1'),
            diveId: Value('dive-1'),
            sourceId: Value('file'),
          ),
        );
    expect(await preview([await seedFinding('file')]), isEmpty);

    await (db.update(db.diveTanks)..where((t) => t.id.equals('tank-1'))).write(
      const DiveTanksCompanion(sourceId: Value(null)),
    );
    await TankPressureSeriesRepository().insertSeries(
      diveId: 'dive-1',
      tankId: 'tank-1',
      sourceId: 'file',
      samples: const [TankPressureSample(timestamp: 0, pressure: 200.0)],
      now: 1000,
    );
    expect(await preview([await seedFinding('file')]), isEmpty);
  });

  // The removal decides ownership by computer as well: a legacy tank of the
  // file source's computer that names no source would go with it.
  test('a file source whose computer owns a legacy tank stays', () async {
    await db
        .into(db.diveComputers)
        .insert(
          const DiveComputersCompanion(
            id: Value('pc'),
            name: Value('Perdix'),
            createdAt: Value(0),
            updatedAt: Value(0),
          ),
        );
    await insertSource('dl', isPrimary: true, raw: true);
    await insertProfile('dl');
    await insertSource('file', computerId: 'pc');
    await db
        .into(db.diveTanks)
        .insert(
          const DiveTanksCompanion(
            id: Value('tank-1'),
            diveId: Value('dive-1'),
            computerId: Value('pc'),
          ),
        );
    expect(await preview([await seedFinding('file')]), isEmpty);
  });

  test(
    'a download of another unit of the model is not this recording',
    () async {
      await insertSource('dl', isPrimary: true, raw: true, serial: '11111111');
      await insertProfile('dl');
      await insertSource('file', serial: '22222222');
      expect(await preview([await seedFinding('file')]), isEmpty);
    },
  );

  test('the download of the file\'s own serial is the one kept', () async {
    await insertSource('dl-a', isPrimary: true, raw: true);
    await insertProfile('dl-a');
    await insertSource('dl-b', raw: true, serial: '22222222', createdDay: 2);
    await insertProfile('dl-b');
    await insertSource('file', serial: '22222222', createdDay: 3);
    final found = (await preview([await seedFinding('file')])).single;
    expect(found.keptSourceId, 'dl-b');
    expect(found.serialToCarry, isNull);
  });

  // A Shearwater's serial is hex in a file and decimal in a download.
  test('a hex serial matches the same Shearwater serial in decimal', () async {
    await insertSource('dl', isPrimary: true, raw: true, serial: '2712847316');
    await insertProfile('dl');
    await insertSource('file', serial: 'a1b2c3d4');
    final found = (await preview([await seedFinding('file')])).single;
    expect(found.keptSourceId, 'dl');
    expect(found.serialToCarry, isNull);
  });

  test('the serial goes to the download that stays at removal', () async {
    await insertSource('dl-a', isPrimary: true, raw: true);
    await insertProfile('dl-a');
    await insertSource('file', serial: '22222222', createdDay: 3);
    final found = await preview([await seedFinding('file')]);
    expect(found.single.keptSourceId, 'dl-a');

    // A download of the file's own serial arrives before the removal.
    await insertSource('dl-b', raw: true, serial: '22222222', createdDay: 2);
    await insertProfile('dl-b');
    final result = await service.removeAll(found);
    expect(result.removed, 1);
    final rows = {
      for (final r in await db.select(db.diveDataSources).get())
        r.id: r.computerSerial,
    };
    expect(rows, {'dl-a': null, 'dl-b': '22222222'});
  });

  test('a manual or HealthKit source is no file source', () async {
    await insertSource('dl', isPrimary: true, raw: true);
    await insertProfile('dl');
    await insertSource('manual', fileFormat: null);
    await insertSource('health', fileFormat: 'healthkit', createdDay: 2);
    expect(
      await preview([await seedFinding('manual'), await seedFinding('health')]),
      isEmpty,
    );
  });

  test('a download restored without its raw data is no file source', () async {
    await insertSource('dl', isPrimary: true, raw: true);
    await insertProfile('dl');
    await insertSource('restored', sourceFormat: 'dive_computer');
    expect(await preview([await seedFinding('restored')]), isEmpty);
  });

  test('a vendor of two words may lead the download\'s model', () async {
    await insertSource(
      'dl',
      isPrimary: true,
      raw: true,
      model: 'Heinrichs Weikamp OSTC 3',
    );
    await insertProfile('dl');
    await insertSource('file', model: 'OSTC 3');
    expect(await preview([await seedFinding('file')]), hasLength(1));
  });

  test('a file serial no download carries stays when another unit was '
      'downloaded', () async {
    await insertSource('dl-b', isPrimary: true, raw: true, serial: '22222222');
    await insertProfile('dl-b');
    await insertSource('dl-blank', raw: true, createdDay: 2);
    await insertProfile('dl-blank');
    await insertSource('file', serial: '11111111', createdDay: 3);
    expect(await preview([await seedFinding('file')]), isEmpty);
  });

  test('a source that gained rows since the preview is not removed', () async {
    await insertSource('dl', isPrimary: true, raw: true);
    await insertProfile('dl');
    await insertSource('file');
    final found = await preview([await seedFinding('file')]);
    expect(found, hasLength(1));

    await db
        .into(db.diveTanks)
        .insert(
          const DiveTanksCompanion(
            id: Value('tank-1'),
            diveId: Value('dive-1'),
            sourceId: Value('file'),
          ),
        );
    final result = await service.removeAll(found);
    expect(result.removed, 0);
    expect(result.failed, 1);
    expect(await sourceIds(), {'dl', 'file'});
  });

  // A file names the model without its vendor where the download names both.
  test('a model named without its vendor still matches the download', () async {
    await insertSource(
      'dl',
      isPrimary: true,
      raw: true,
      model: 'Shearwater Perdix 2',
    );
    await insertProfile('dl');
    await insertSource('file', model: 'Perdix 2');
    expect(
      (await preview([await seedFinding('file')])).single.sourceId,
      'file',
    );
  });

  test('a model that only shares a word with the download stays', () async {
    await insertSource('dl', isPrimary: true, raw: true, model: 'Perdix 2');
    await insertProfile('dl');
    await insertSource('file', model: '2');
    expect(await preview([await seedFinding('file')]), isEmpty);
  });

  test('without a download of the same model the file source stays', () async {
    await insertSource('dl', isPrimary: true, raw: true, model: 'Teric');
    await insertProfile('dl');
    await insertSource('file');
    expect(await preview([await seedFinding('file')]), isEmpty);
  });

  test(
    'a download without a profile of its own keeps the file source',
    () async {
      await insertSource('dl', isPrimary: true, raw: true);
      await insertSource('file');
      expect(await preview([await seedFinding('file')]), isEmpty);
    },
  );

  test(
    'the primary source and a source with raw data are never removed',
    () async {
      await insertSource('file', isPrimary: true);
      await insertSource('dl', raw: true);
      await insertProfile('dl');
      expect(await preview([await seedFinding('file')]), isEmpty);
      expect(await preview([await seedFinding('dl')]), isEmpty);
    },
  );

  test('a serial already on the download is not overwritten', () async {
    await insertSource('dl', isPrimary: true, raw: true, serial: '11111111');
    await insertProfile('dl');
    await insertSource('file', serial: ' 11111111 ');
    final found = await preview([await seedFinding('file')]);
    expect(found.single.serialToCarry, isNull);
  });

  // A Shearwater file keeps its serial as hex text; the download's row
  // holds the uppercase hex the computer shows.
  test(
    'a carried Shearwater serial takes the form a download stores',
    () async {
      await insertSource('dl', isPrimary: true, raw: true);
      await insertProfile('dl');
      await insertSource('file', serial: 'a1b2c3d4');
      final found = await preview([await seedFinding('file')]);
      expect(found.single.serialToCarry, 'A1B2C3D4');
    },
  );

  // The detector reports an identical copy of a recording once, so a file
  // source that exactly repeats the download raises no finding at all.
  test('a file source no finding names is found through the library', () async {
    await insertSource('dl', isPrimary: true, raw: true);
    await insertProfile('dl');
    await insertSource('copy');

    final others = await service.fileSourcesBesideDownloads();
    expect(others, [('dive-1', 'copy')]);
    final found = await service.previewAll(const [], others: others);
    expect(found.single.sourceId, 'copy');
    expect(found.single.findingIds, isEmpty);

    final result = await service.removeAll(found);
    expect(result.removed, 1);
    expect(await sourceIds(), {'dl'});
  });

  test('the library search keeps to the diver and to dives with a '
      'download', () async {
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: const Value('diver-a'),
            name: const Value('A'),
            createdAt: Value(baseTime),
            updatedAt: Value(baseTime),
          ),
        );
    await (db.update(db.dives)..where((t) => t.id.equals('dive-1'))).write(
      const DivesCompanion(diverId: Value('diver-a')),
    );
    await insertDive('dive-2');
    await insertSource('dl', isPrimary: true, raw: true);
    await insertProfile('dl');
    await insertSource('copy');
    // A manual entry is no file source, so the search leaves it out.
    await insertSource('manual', fileFormat: null, createdDay: 2);
    // A dive with only file sources has no download to keep.
    await insertSource('lone-a', diveId: 'dive-2', isPrimary: true);
    await insertSource('lone-b', diveId: 'dive-2');

    expect(await service.fileSourcesBesideDownloads(diverId: 'diver-a'), [
      ('dive-1', 'copy'),
    ]);
    expect(
      await service.fileSourcesBesideDownloads(diverId: 'diver-b'),
      isEmpty,
    );
    // An inbox opened from other dives cleans up only those.
    expect(
      await service.fileSourcesBesideDownloads(diveIds: {'dive-2'}),
      isEmpty,
    );
    expect(await service.fileSourcesBesideDownloads(diveIds: {'dive-1'}), [
      ('dive-1', 'copy'),
    ]);
  });

  // Without a serial on the file, nothing says which unit it repeats when
  // the dive holds downloads of two of the model.
  test('a file source without a serial stays beside two units of the '
      'model', () async {
    await insertSource('dl-a', isPrimary: true, raw: true, serial: '11111111');
    await insertProfile('dl-a');
    await insertSource('dl-b', raw: true, serial: '22222222', createdDay: 2);
    await insertProfile('dl-b');
    await insertSource('file', createdDay: 3);
    expect(await preview([await seedFinding('file')]), isEmpty);
  });

  test('a file serial goes to no download when two lack one', () async {
    await insertSource('dl-a', isPrimary: true, raw: true);
    await insertProfile('dl-a');
    await insertSource('dl-b', raw: true, createdDay: 2);
    await insertProfile('dl-b');
    await insertSource('file', serial: '33333333', createdDay: 3);
    expect(await preview([await seedFinding('file')]), isEmpty);
  });

  test('only open source conflict findings are candidates', () {
    QualityFinding f(String detector, QualityStatus status) => QualityFinding(
      id: '$detector-$status',
      diveId: 'dive-1',
      detectorId: detector,
      detectorVersion: 1,
      category: QualityCategory.source,
      severity: QualitySeverity.info,
      status: status,
      params: const {'sourceId': 's'},
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    expect(
      RedundantFileSourceService.candidatesIn([
        f('source_conflict', QualityStatus.open),
        f('source_conflict', QualityStatus.dismissed),
        f('clock_offset', QualityStatus.open),
      ]).map((x) => x.id),
      ['source_conflict-QualityStatus.open'],
    );
  });
}
