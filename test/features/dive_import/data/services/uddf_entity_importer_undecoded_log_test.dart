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
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_types/data/repositories/dive_type_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_set_repository_impl.dart';
import 'package:submersion/features/tags/data/repositories/tag_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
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
    List<Map<String, dynamic>> dives, {
    ImportFormat? format,
  }) async {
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
      sourceFormat: format,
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

  group("a log kept beside MacDive's own profile", () {
    Map<String, dynamic> macDiveDive() => {
      ...dive(1, log: log('Suunto', 'EON Steel', 0, 9)),
      'runtime': const Duration(seconds: 180),
      'tanks': [
        {'gasMix': const GasMix(o2: 21), 'startPressure': 200.0},
        {'gasMix': const GasMix(o2: 50), 'startPressure': 180.0},
      ],
      'profile': [
        for (final (time, depth, bar) in [
          (0, 0.0, 200.0),
          (90, 25.0, 150.0),
          (180, 5.0, 120.0),
        ])
          {
            'timestamp': time,
            'depth': depth,
            'allTankPressures': [
              {'pressure': bar, 'tankIndex': 0},
            ],
          },
      ],
    };
    Future<ReparseBatchResult> decode(
      String diveId,
      pigeon.ParsedDive result,
    ) => ReparseBatchService(
      ReparseService(db: db),
      scheduleRefresh: (_) {},
      registerTransmitters: (_) async {},
    ).run([diveId], parseFn: (vendor, product, model, raw) async => result);
    Future<List<String>> profiles() async => [
      for (final row in await db.select(db.diveProfileSeries).get()) row.id,
    ];

    test('adds its gas switches and gives the dive one profile', () async {
      final source = (await import([
        macDiveDive(),
      ], format: ImportFormat.macdiveSqlite)).single;
      final before = await profiles();
      expect(before, hasLength(1));
      expect(await db.select(db.gasSwitches).get(), isEmpty);

      final result = await decode(source.diveId, _withSwitch);

      expect((result.succeeded, result.profilesPreserved), (1, 0));
      final after = await profiles();
      expect(after, hasLength(1));
      expect(after, isNot(before));
      final tanks = await (db.select(
        db.diveTanks,
      )..orderBy([(t) => OrderingTerm(expression: t.tankOrder)])).get();
      expect(tanks.map((t) => t.o2Percent), [21, 50]);
      final change = (await db.select(db.gasSwitches).get()).single;
      expect((change.timestamp, change.tankId), (120, tanks.last.id));
    });

    test("leaves MacDive's profile alone when it does not fit", () async {
      final source = (await import([
        macDiveDive(),
      ], format: ImportFormat.macdiveSqlite)).single;
      final before = await profiles();

      final result = await decode(source.diveId, _parsedAt(200));

      expect(result.failed, 1);
      expect(await profiles(), before);
      expect(await db.select(db.tankPressureSeries).get(), isNotEmpty);
    });
  });
}

/// The dive's 21% to 50% switch, 120 s in.
final _withSwitch = pigeon.ParsedDive(
  fingerprint: 'fp',
  dateTimeYear: 2024,
  dateTimeMonth: 3,
  dateTimeDay: 1,
  dateTimeHour: 10,
  dateTimeMinute: 0,
  dateTimeSecond: 0,
  maxDepthMeters: 30,
  avgDepthMeters: 14,
  durationSeconds: 180,
  samples: [
    pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0, gasMixIndex: 0),
    pigeon.ProfileSample(timeSeconds: 60, depthMeters: 30),
    pigeon.ProfileSample(timeSeconds: 120, depthMeters: 21, gasMixIndex: 1),
    pigeon.ProfileSample(timeSeconds: 180, depthMeters: 5),
  ],
  tanks: const [],
  gasMixes: [
    pigeon.GasMix(index: 0, o2Percent: 21, hePercent: 0),
    pigeon.GasMix(index: 1, o2Percent: 50, hePercent: 0),
  ],
  events: const [],
);

pigeon.ParsedDive _parsedAt(double depth) => pigeon.ParsedDive(
  fingerprint: 'fp',
  dateTimeYear: 2024,
  dateTimeMonth: 3,
  dateTimeDay: 1,
  dateTimeHour: 10,
  dateTimeMinute: 0,
  dateTimeSecond: 0,
  maxDepthMeters: depth,
  avgDepthMeters: depth / 2,
  durationSeconds: 180,
  samples: [
    pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
    pigeon.ProfileSample(timeSeconds: 60, depthMeters: depth),
    pigeon.ProfileSample(timeSeconds: 180, depthMeters: 5),
  ],
  tanks: const [],
  gasMixes: const [],
  events: const [],
);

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
