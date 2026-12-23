import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/export/models/uddf_import_result.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_batch_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_types/data/repositories/dive_type_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_set_repository_impl.dart';
import 'package:submersion/features/tags/data/repositories/tag_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/universal_import/data/models/undecoded_dive_log.dart';
import 'package:submersion/features/universal_import/data/services/dive_computer_descriptor_index.dart';

import '../../../../helpers/test_database.dart';

/// A browser cannot decode a dive computer's raw log, so the import keeps it
/// where Re-parse dives looks (issue #4165).
void main() {
  late AppDatabase db;
  const diverId = 'diver-1';

  setUp(() async {
    db = await setUpTestDatabase();
    await db
        .into(db.divers)
        .insert(
          const DiversCompanion(
            id: Value(diverId),
            name: Value('Test Diver'),
            createdAt: Value(0),
            updatedAt: Value(0),
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  Future<List<DiveDataSourcesData>> import(
    List<Map<String, dynamic>> dives,
  ) async {
    await UddfEntityImporter().import(
      data: UddfImportResult(dives: dives),
      selections: UddfImportSelections(
        dives: {for (var i = 0; i < dives.length; i++) i},
      ),
      repositories: ImportRepositories(
        tripRepository: TripRepository(),
        equipmentRepository: EquipmentRepository(),
        equipmentSetRepository: EquipmentSetRepository(),
        buddyRepository: BuddyRepository(),
        diveCenterRepository: DiveCenterRepository(),
        certificationRepository: CertificationRepository(),
        tagRepository: TagRepository(),
        diveTypeRepository: DiveTypeRepository(),
        siteRepository: SiteRepository(),
        diveRepository: DiveRepository(),
        tankPressureRepository: TankPressureRepository(),
        courseRepository: CourseRepository(),
        diveComputerRepository: DiveComputerRepository(),
      ),
      diverId: diverId,
    );
    return (db.select(
      db.diveDataSources,
    )..orderBy([(t) => OrderingTerm(expression: t.entryTime)])).get();
  }

  Map<String, dynamic> dive(int day, {UndecodedDiveLog? log, String? uuid}) => {
    'dateTime': DateTime.utc(2024, 3, day, 10),
    'maxDepth': 30.0,
    'diveComputerModel': 'Teric',
    'diveComputerSerial': 'AABB1234',
    'sourceUuid': ?uuid,
    UndecodedDiveLog.mapKey: ?log,
  };

  UndecodedDiveLog log(String vendor, String product, int model, int byte) =>
      UndecodedDiveLog(
        computer: DiveComputerModel(
          vendor: vendor,
          product: product,
          model: model,
        ),
        bytes: Uint8List.fromList(List.filled(40, byte)),
      );

  test('the log and its computer are kept beside the usual fields', () async {
    final source = (await import([
      dive(1, log: log('Shearwater', 'Teric', 8, 7), uuid: 'u-1'),
    ])).single;

    expect(source.rawData, List.filled(40, 7));
    expect(source.descriptorVendor, 'Shearwater');
    expect(source.descriptorProduct, 'Teric');
    expect(source.descriptorModel, 8);
    expect(source.isPrimary, isTrue);
    expect(source.sourceUuid, 'u-1');
    expect(source.computerId, isNotNull);
    // No download produced it, so there is none to resume from.
    expect(source.rawFingerprint, isNull);
  });

  test('a dive without one stores none', () async {
    final source = (await import([dive(1)])).single;

    expect(source.rawData, isNull);
    expect(source.descriptorVendor, isNull);
    expect(source.descriptorProduct, isNull);
    expect(source.descriptorModel, isNull);
  });

  test('Re-parse dives decodes the kept logs', () async {
    final sources = await import([
      dive(1, log: log('Shearwater', 'Teric', 8, 7)),
      dive(2, log: log('Suunto', 'EON Steel', 0, 9)),
      dive(3),
    ]);
    final diveIds = [for (final s in sources) s.diveId];
    final handed = <(String, String, int, int)>[];

    final result =
        await ReparseBatchService(
          ReparseService(db: db),
          scheduleRefresh: (_) {},
          registerTransmitters: (_) async {},
        ).run(
          diveIds,
          parseFn: (vendor, product, model, raw) async {
            handed.add((vendor, product, model, raw.first));
            return _parsed(raw.first == 7 ? 1 : 2);
          },
        );

    expect(handed, [
      ('Shearwater', 'Teric', 8, 7),
      ('Suunto', 'EON Steel', 0, 9),
    ]);
    expect((result.succeeded, result.skipped, result.failed), (2, 1, 0));
    final profiled = await (db.selectOnly(
      db.diveProfileSeries,
      distinct: true,
    )..addColumns([db.diveProfileSeries.diveId])).get();
    expect(
      profiled.map((r) => r.read(db.diveProfileSeries.diveId)).toSet(),
      diveIds.take(2).toSet(),
    );
  });
}

pigeon.ParsedDive _parsed(int day) => pigeon.ParsedDive(
  fingerprint: 'fp',
  dateTimeYear: 2024,
  dateTimeMonth: 3,
  dateTimeDay: day,
  dateTimeHour: 10,
  dateTimeMinute: 0,
  dateTimeSecond: 0,
  maxDepthMeters: 25,
  avgDepthMeters: 14,
  durationSeconds: 180,
  samples: [
    pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
    pigeon.ProfileSample(timeSeconds: 60, depthMeters: 25),
    pigeon.ProfileSample(timeSeconds: 180, depthMeters: 5),
  ],
  tanks: const [],
  gasMixes: const [],
  events: const [],
);
