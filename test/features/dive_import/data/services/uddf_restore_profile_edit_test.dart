// A restored backup keeps a single-source dive's profile edit an edit, with
// the computer's recording beneath it, so a re-parse keeps the diver's edit
// rather than replacing it with the computer's recording.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/export/uddf/uddf_export_profiles.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart'
    as domain;

import '../../../../helpers/test_database.dart';
import '../../../../helpers/uddf_restore.dart';

void main() {
  const diverId = 'diver-restore-profile-edit';
  late AppDatabase db;
  late DiveRepository repository;
  late ProfileSeriesRepository series;
  late String computerId;
  final stamp = DateTime.utc(2026, 3, 1, 12);

  const recorded = [(0, 0.0), (60, 20.0), (120, 0.0)];
  const edited = [(0, 0.0), (60, 18.0), (120, 0.0)];

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
    series = ProfileSeriesRepository();
    await DiverRepository().createDiver(
      domain.Diver(
        id: diverId,
        name: 'Test Diver',
        isDefault: true,
        createdAt: stamp,
        updatedAt: stamp,
      ),
    );
    computerId = (await DiveComputerRepository().createComputer(
      domain.DiveComputer(
        id: '',
        name: 'Perdix',
        model: 'Perdix',
        serialNumber: 'SN-1',
        diverId: diverId,
        createdAt: stamp,
        updatedAt: stamp,
      ),
    )).id;
  });

  tearDown(() async => tearDownTestDatabase());

  /// A downloaded dive whose profile the diver then edited.
  Future<void> seedEditedDive() async {
    await repository.createDive(
      domain.Dive(
        id: 'dive-a',
        diveNumber: 1,
        diverId: diverId,
        dateTime: DateTime.utc(2026, 3, 1, 9),
      ),
    );
    await repository.saveComputerReading(
      DiveDataSourcesCompanion(
        id: const Value('src-a'),
        diveId: const Value('dive-a'),
        isPrimary: const Value(true),
        computerId: Value(computerId),
        computerModel: const Value('Perdix'),
        computerSerial: const Value('SN-1'),
        sourceFormat: const Value('dive_computer'),
        importedAt: Value(stamp),
        createdAt: Value(stamp),
      ),
    );
    await series.insertSeries(
      diveId: 'dive-a',
      computerId: computerId,
      sourceId: 'src-a',
      isEdit: false,
      samples: [
        for (final (t, d) in recorded) ProfileSample(timestamp: t, depth: d),
      ],
    );
    await repository.saveEditedProfile('dive-a', [
      for (final (t, d) in edited)
        domain.DiveProfilePoint(timestamp: t, depth: d),
    ]);
  }

  /// A full backup, read through the loader the settings export uses.
  Future<String> backup() async {
    final dives = await repository.getAllDives(diverId: diverId);
    return UddfFullExportService().generateAllDataXmlForTest(
      dives: dives,
      loadDiveChunk: databaseUddfDiveChunks(
        diveRepository: repository,
        tankPressureRepository: TankPressureRepository(),
        fetchSources: (ids) => repository.getSourcesForExport(ids),
      ),
    );
  }

  Future<String> restoredDiveId() async => (await db.select(db.dives).get())
      .singleWhere((row) => row.id != 'dive-a')
      .id;

  List<(int, double)> samplesOf(List<domain.DiveProfilePoint> points) => [
    for (final p in points) (p.timestamp, p.depth),
  ];

  test('the restored live profile is the edit, the recording beneath '
      'it', () async {
    await seedEditedDive();

    await restoreUddfDives(await backup(), diverId: diverId);

    final diveId = await restoredDiveId();
    final source = await (db.select(
      db.diveDataSources,
    )..where((t) => t.diveId.equals(diveId))).getSingle();
    final identities = await series.getIdentitiesForDive(diveId);
    final live = identities.where((s) => s.isPrimary).toList();
    expect(live, hasLength(1));
    expect(live.single.isEdit, isTrue);
    expect(live.single.computerId, isNull);
    expect(live.single.sourceId, source.id);
    expect(await series.liveEditIds(diveId), {live.single.id});

    final beneath = identities.where((s) => !s.isPrimary).toList();
    expect(beneath, hasLength(1));
    expect(beneath.single.isEdit, isNot(isTrue));
    expect(beneath.single.computerId, source.computerId);
    expect(beneath.single.sourceId, source.id);
    final recording = await series.getSeriesById(beneath.single.id);
    expect([
      for (final s in recording!.samples) (s.timestamp, s.depth),
    ], recorded);
    final dive = await repository.getDiveById(diveId);
    expect(samplesOf(dive!.profile), edited);
  });

  test('a re-parse of the restored dive keeps the diver\'s edit', () async {
    await seedEditedDive();
    await restoreUddfDives(await backup(), diverId: diverId);
    final diveId = await restoredDiveId();
    final source = await (db.select(
      db.diveDataSources,
    )..where((t) => t.diveId.equals(diveId))).getSingle();

    await ReparseService(db: db).applyParsedUpdate(
      diveId: diveId,
      sourceRowId: source.id,
      parsed: pigeon.ParsedDive(
        fingerprint: 'fp',
        dateTimeYear: 2026,
        dateTimeMonth: 3,
        dateTimeDay: 1,
        dateTimeHour: 9,
        dateTimeMinute: 0,
        dateTimeSecond: 0,
        maxDepthMeters: 20.0,
        avgDepthMeters: 12.0,
        durationSeconds: 120,
        diveMode: 'oc',
        samples: [
          for (final (t, d) in recorded)
            pigeon.ProfileSample(timeSeconds: t, depthMeters: d),
        ],
        tanks: const [],
        gasMixes: const [],
        events: const [],
      ),
      descriptorVendor: 'Shearwater',
      descriptorProduct: 'Perdix',
      descriptorModel: 0,
      libdivecomputerVersion: null,
    );

    final dive = await repository.getDiveById(diveId);
    expect(samplesOf(dive!.profile), edited);
    expect(await series.liveEditIds(diveId), hasLength(1));
  });
}
