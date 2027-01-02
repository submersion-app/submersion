import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/export/models/uddf_import_result.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_types/data/repositories/dive_type_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_set_repository_impl.dart';
import 'package:submersion/features/tags/data/repositories/tag_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_dive_mapper.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';

import '../../helpers/test_database.dart';

/// Issue #6332: a Diving Log import writes no note line that says nothing.
void main() {
  ImportPayload payload({
    String? comments = 'Great reef.',
    String? suit = 'Black suit',
    String? gas,
    String? altitude,
    String? gear,
    String? moreGear,
    double? oxygen,
    List<DivingLogRawTank>? tanks,
  }) => DivingLogDiveMapper.toPayload(
    DivingLogLogbook(
      capabilities: const DivingLogCapabilities(tables: {}, columns: {}),
      equipmentById: {
        if (gear != null)
          1: DivingLogRawEquipment(id: 1, object: gear, manufacturer: 'Acme'),
        if (moreGear != null) 2: DivingLogRawEquipment(id: 2, object: moreGear),
      },
      dives: [
        DivingLogRawDive(
          id: 1,
          diveDate: '2024-06-01',
          comments: comments,
          divesuit: suit,
          gasDescription: gas,
          altitude: altitude,
          tanks:
              tanks ??
              [
                if (oxygen != null)
                  DivingLogRawTank(
                    tankId: 1,
                    sizeLiters: 12,
                    o2Percent: oxygen,
                  ),
              ],
          equipmentIds: [if (gear != null) 1, if (moreGear != null) 2],
        ),
      ],
    ),
  );

  Object? notesOf(ImportPayload p) =>
      p.entitiesOf(ImportEntityType.dives).single['notes'];

  group('the mapper', () {
    test('writes neither a plain gas name nor the lowest altitude range', () {
      final p = payload(suit: null, gas: 'Air', altitude: '0m ... 850m');
      expect(notesOf(p), 'Great reef.');
    });

    test('keeps "Nitrox" while no cylinder has a mix', () {
      expect(
        notesOf(payload(suit: null, gas: 'Nitrox')),
        'Great reef.\n\nGas / computer settings: Nitrox',
      );
      expect(
        notesOf(payload(suit: null, gas: 'Nitrox', oxygen: 32)),
        'Great reef.',
      );
    });

    for (final oxygen in [0.0, 20.9, 22.0]) {
      test('keeps "Nitrox" beside a cylinder with $oxygen% oxygen', () {
        expect(
          notesOf(payload(suit: null, gas: 'Nitrox', oxygen: oxygen)),
          'Great reef.\n\nGas / computer settings: Nitrox',
        );
      });
    }

    test('keeps "Trimix" while no cylinder has helium', () {
      ImportPayload trimix({double? helium}) => payload(
        suit: null,
        gas: 'Trimix',
        tanks: [
          DivingLogRawTank(tankId: 1, sizeLiters: 24, hePercent: helium),
          const DivingLogRawTank(tankId: 2, sizeLiters: 7, o2Percent: 50),
        ],
      );
      expect(
        notesOf(trimix()),
        'Great reef.\n\nGas / computer settings: Trimix',
      );
      expect(notesOf(trimix(helium: 45)), 'Great reef.');
    });

    test('keeps a higher range and settings that say something', () {
      final p = payload(
        suit: null,
        gas: 'Nitrox 32',
        altitude: '850m ... 1700m',
      );
      expect(
        notesOf(p),
        'Great reef.\n\n'
        'Altitude / surface pressure: 850m ... 1700m\n'
        'Gas / computer settings: Nitrox 32',
      );
    });

    test('keeps the suit when the dive lists no wetsuit or drysuit', () {
      expect(notesOf(payload()), 'Great reef.\n\nSuit: Black suit');
      expect(
        notesOf(payload(gear: 'Go Sport Fins')),
        'Great reef.\n\nSuit: Black suit',
      );
    });

    for (final part in [
      'Drysuit gloves',
      'Wetsuit hood',
      'Wet suit boots',
      'Drysuit wrist seals',
    ]) {
      test('keeps the suit when the dive lists only "$part"', () {
        expect(notesOf(payload(gear: part)), 'Great reef.\n\nSuit: Black suit');
      });
    }

    for (final suit in ['Wetsuit 5mm', 'Drysuit', 'Wetsuit + hood']) {
      test('leaves the suit out when the dive lists "$suit"', () {
        final p = payload(gear: suit);
        expect(notesOf(p), 'Great reef.');
        expect(notesOf(payload(comments: null, gear: suit)), isNull);
      });
    }
  });

  group('the import', () {
    late AppDatabase db;
    setUp(() async {
      db = await setUpTestDatabase();
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.divers)
          .insert(
            DiversCompanion(
              id: const Value('diver-1'),
              name: const Value('Test Diver'),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    });
    tearDown(tearDownTestDatabase);

    Future<String> importNotes(
      ImportPayload p, {
      required Set<int> gear,
    }) async {
      await UddfEntityImporter().import(
        data: UddfImportResult(
          equipment: p.entitiesOf(ImportEntityType.equipment),
          dives: p.entitiesOf(ImportEntityType.dives),
        ),
        selections: UddfImportSelections(equipment: gear, dives: const {0}),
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
        ),
        diverId: 'diver-1',
      );
      return (await db.select(db.dives).get()).single.notes;
    }

    test('a linked wetsuit replaces the suit line', () async {
      final notes = await importNotes(payload(gear: 'Wetsuit 5mm'), gear: {0});
      expect(notes, 'Great reef.');
      final item = (await db.select(db.equipment).get()).single;
      expect(item.type, EquipmentType.wetsuit.name);
      expect(await db.select(db.diveEquipment).get(), hasLength(1));
    });

    test('the suit line comes back when its gear is not imported', () async {
      final notes = await importNotes(
        payload(gear: 'Wetsuit 5mm', gas: 'Nitrox 32'),
        gear: const {},
      );
      expect(await db.select(db.diveEquipment).get(), isEmpty);
      expect(
        notes,
        'Great reef.\n\nSuit: Black suit\n\n'
        'Gas / computer settings: Nitrox 32',
      );
    });

    test(
      'the suit line comes back when only its gloves are imported',
      () async {
        final notes = await importNotes(
          payload(gear: 'Drysuit', moreGear: 'Drysuit gloves'),
          gear: const {1},
        );
        expect(
          (await db.select(db.equipment).get()).single.name,
          'Drysuit gloves',
        );
        expect(await db.select(db.diveEquipment).get(), hasLength(1));
        expect(notes, 'Great reef.\n\nSuit: Black suit');
      },
    );
  });
}
