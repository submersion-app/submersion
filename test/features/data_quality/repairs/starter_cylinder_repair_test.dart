import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive, DiveTank;
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/quality_context_builder.dart';
import 'package:submersion/features/data_quality/data/services/quality_prefilters.dart';
import 'package:submersion/features/data_quality/data/services/quality_repair_executor.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/services/starter_cylinder_store.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/starter_cylinder.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';

import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/test_database.dart';

/// Issue #5798: the repair that removes an untouched default cylinder an
/// earlier merge kept beside the computer's, and its undo.
void main() {
  const diverId = 'diver1';
  late AppDatabase db;
  late DiveRepository diveRepo;
  late QualityFindingsRepository findingsRepo;
  late QualityRepairExecutor executor;
  late StarterCylinder starter;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement('PRAGMA foreign_keys = OFF');
    // The executor queues a targeted rescan; keep it out of the test zone.
    QualityScanScheduler.enabled = false;
    diveRepo = DiveRepository();
    findingsRepo = QualityFindingsRepository();
    executor = QualityRepairExecutor();
    await DiverSettingsRepository().getOrCreateSettingsForDiver(diverId);
    starter = (await readStarterCylinder(diverId))!;
  });
  tearDown(() {
    applyGlobalTestDefaults();
    return tearDownTestDatabase();
  });

  DiveTank placeholder() => DiveTank(
    id: 'placeholder',
    volume: starter.volume,
    workingPressure: starter.workingPressure,
    material: starter.material,
    presetName: starter.presetName,
    startPressure: starter.startPressure,
    endPressure: 50,
  );

  Future<void> diveWith(List<DiveTank> tanks) => diveRepo.createDive(
    Dive(
      id: 'd1',
      diverId: diverId,
      dateTime: DateTime.utc(2026, 7, 1),
      tanks: tanks,
    ),
  );

  // The Perdix's EAN50 bailout, by the index it read it at.
  const bailout = DiveTank(
    id: 'ean50',
    gasMix: GasMix(o2: 50),
    order: 1,
    sourceTankIndex: 0,
  );

  Future<QualityFinding> seedFinding() async {
    final finding = QualityFinding(
      id: qualityFindingId(
        diveId: 'd1',
        detectorId: 'starter_cylinder',
        discriminator: 'tank:placeholder',
      ),
      diveId: 'd1',
      detectorId: 'starter_cylinder',
      detectorVersion: 1,
      category: QualityCategory.tank,
      severity: QualitySeverity.warning,
      status: QualityStatus.open,
      createdAt: DateTime.utc(2026, 7, 17),
      updatedAt: DateTime.utc(2026, 7, 17),
    );
    await findingsRepo.applyScanResults(
      scopeDiveIds: {'d1'},
      ranDetectorIds: {'starter_cylinder'},
      produced: [finding],
    );
    return finding;
  }

  Future<List<String>> tankIds() async => [
    for (final t in (await diveRepo.getDiveById('d1'))!.tanks) t.id,
  ];

  test('the scan context carries the diver\'s starter cylinder', () async {
    await diveWith([placeholder(), bailout]);
    final ctx = (await QualityContextBuilder().buildAll(['d1'])).single;
    expect(ctx.starterCylinder?.volume, starter.volume);
    expect(ctx.starterCylinder?.startPressure, starter.startPressure);
  });

  test('the prefilter offers a dive holding the starter shape', () async {
    await diveWith([placeholder(), bailout]);
    final candidates = await QualityPrefilters().candidatesByDetector();
    expect(candidates['starter_cylinder'], {'d1'});
  });

  test('the prefilter passes over a dive no computer read', () async {
    await diveWith([placeholder()]);
    final candidates = await QualityPrefilters().candidatesByDetector();
    expect(candidates['starter_cylinder'], isEmpty);
  });

  test('removes the placeholder, resolves the finding, undo restores '
      'it', () async {
    await diveWith([placeholder(), bailout]);
    final finding = await seedFinding();

    final result = await executor.removeStarterCylinder(
      diveId: 'd1',
      tankId: 'placeholder',
      findingId: finding.id,
    );

    expect(result.changed, isTrue);
    expect(await tankIds(), ['ean50']);
    expect(
      (await findingsRepo.getFindings(diveId: 'd1')).single.status,
      QualityStatus.resolved,
    );

    await result.undo!();

    expect(await tankIds(), containsAll(['placeholder', 'ean50']));
    final tombstones = await (db.select(
      db.deletionLog,
    )..where((t) => t.recordId.equals('placeholder'))).get();
    expect(tombstones, isEmpty);
  });

  test('undo names the cylinder on the profile event again', () async {
    await diveWith([placeholder(), bailout]);
    await db
        .into(db.diveProfileEvents)
        .insert(
          DiveProfileEventsCompanion.insert(
            id: 'e1',
            diveId: 'd1',
            timestamp: 600,
            eventType: 'bookmark',
            tankId: const Value('placeholder'),
            createdAt: 1,
          ),
        );
    final finding = await seedFinding();

    final result = await executor.removeStarterCylinder(
      diveId: 'd1',
      tankId: 'placeholder',
      findingId: finding.id,
    );
    Future<String?> linked() async => (await (db.select(
      db.diveProfileEvents,
    )..where((e) => e.id.equals('e1'))).getSingle()).tankId;
    expect(await linked(), isNull);

    await result.undo!();

    expect(await linked(), 'placeholder');
  });

  test('reads the cylinders without decoding the profile', () async {
    await diveWith([placeholder(), bailout]);
    final finding = await seedFinding();

    final result =
        await QualityRepairExecutor(
          diveRepository: _NoSampleDecode(),
        ).removeStarterCylinder(
          diveId: 'd1',
          tankId: 'placeholder',
          findingId: finding.id,
        );

    expect(result.changed, isTrue);
    expect(await tankIds(), ['ean50']);
  });

  test('a cylinder edited since the scan stays', () async {
    await diveWith([placeholder().copyWith(endPressure: 80), bailout]);
    final finding = await seedFinding();

    final result = await executor.removeStarterCylinder(
      diveId: 'd1',
      tankId: 'placeholder',
      findingId: finding.id,
    );

    expect(result.changed, isFalse);
    expect(await tankIds(), containsAll(['placeholder', 'ean50']));
  });
}

/// A repository whose sample-decoding single-dive read fails: the starter
/// checks run inside a write transaction and must read cylinders only, and
/// decode any samples a dive still needs off the UI isolate.
class _NoSampleDecode implements DiveRepository {
  final _real = DiveRepository();

  @override
  Future<Dive?> getDiveById(String id) =>
      throw StateError('decoded every sample of $id');

  @override
  Future<List<Dive>> getDivesByIdsWithoutSamples(
    List<String> ids, {
    bool offUiIsolate = false,
    int chunkSize = kSeriesIdChunkSize,
  }) {
    // A dive that needs its samples is still decoded here: off the UI
    // isolate, as getDiveById does it.
    if (!offUiIsolate) throw StateError('would decode on the UI isolate');
    return _real.getDivesByIdsWithoutSamples(
      ids,
      offUiIsolate: offUiIsolate,
      chunkSize: chunkSize,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
