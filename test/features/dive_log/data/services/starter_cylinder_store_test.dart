import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' hide Dive, DiveTank;
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/starter_cylinder_store.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/dive_consolidation_builder.dart';
import 'package:submersion/features/dive_log/domain/services/starter_cylinder.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';

import '../../../../helpers/test_database.dart';

/// A hand-logged dive keeps the new-dive form's default cylinder until a
/// computer's data arrives; one the computer recorded no gas for is a
/// placeholder and goes (issue #5798).
void main() {
  const diverId = 'diver1';
  late AppDatabase db;
  late DiveRepository dives;
  late StarterCylinder starter;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement('PRAGMA foreign_keys = OFF');
    dives = DiveRepository();
    await DiverSettingsRepository().getOrCreateSettingsForDiver(diverId);
    starter = (await readStarterCylinder(diverId))!;
  });

  tearDown(tearDownTestDatabase);

  /// The cylinder the form adds from [starter], as `newSittingTank` does.
  DiveTank placeholder({String id = 'placeholder', int order = 0}) => DiveTank(
    id: id,
    volume: starter.volume,
    workingPressure: starter.workingPressure,
    material: starter.material,
    presetName: starter.presetName,
    startPressure: starter.startPressure,
    endPressure: 50,
    order: order,
  );

  /// A hand-entered 100% oxygen supply with real pressures: the diver's.
  DiveTank oxygen({int order = 1}) => DiveTank(
    id: 'oxygen',
    gasMix: const GasMix(o2: 100),
    volume: 3,
    startPressure: 180,
    endPressure: 120,
    role: TankRole.oxygenSupply,
    order: order,
  );

  Future<void> seedDive(
    String id, {
    required List<DiveTank> tanks,
    String? computerId,
  }) async {
    final entry = DateTime.utc(2026, 12, 1, 9);
    await dives.createDive(
      Dive(
        id: id,
        diverId: diverId,
        dateTime: entry,
        entryTime: entry,
        runtime: const Duration(minutes: 60),
        maxDepth: 40,
        tanks: tanks,
        profile: const [
          DiveProfilePoint(timestamp: 0, depth: 0),
          DiveProfilePoint(timestamp: 1800, depth: 40),
          DiveProfilePoint(timestamp: 3600, depth: 0),
        ],
      ),
    );
    if (computerId != null) {
      await (db.update(db.dives)..where((t) => t.id.equals(id))).write(
        DivesCompanion(computerId: Value(computerId)),
      );
    }
  }

  Future<List<double>> storedGases(String diveId) async => [
    for (final t
        in await (db.select(db.diveTanks)
              ..where((t) => t.diveId.equals(diveId))
              ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]))
            .get())
      t.o2Percent,
  ];

  group('readStarterCylinder', () {
    test('reads the default preset the new-dive form starts with', () {
      expect(starter.presetName?.toLowerCase(), 'al80');
      expect(starter.volume, closeTo(11.1, 0.05));
      expect(starter.startPressure, 200);
    });

    test('none without a diver or a settings row', () async {
      expect(await readStarterCylinder(null), isNull);
      expect(await readStarterCylinder('nobody'), isNull);
    });
  });

  group('removeUnclaimedStarterCylinders', () {
    test('reads the cylinders without decoding the profile', () async {
      await seedDive('hand', tanks: [placeholder(), oxygen()]);

      final removed = await removeUnclaimedStarterCylinders('hand', const [
        GasMix(o2: 50),
      ], dives: _NoSampleDecode());

      expect(removed, 1);
    });

    test('removes the placeholder the computer recorded no gas for', () async {
      await seedDive('hand', tanks: [placeholder(), oxygen()]);

      final removed = await removeUnclaimedStarterCylinders('hand', const [
        GasMix(o2: 50),
        GasMix(o2: 18, he: 49),
      ]);

      expect(removed, 1);
      expect(await storedGases('hand'), [100]);
      final tombstones = await (db.select(
        db.deletionLog,
      )..where((t) => t.entityType.equals('diveTanks'))).get();
      expect(tombstones.map((t) => t.recordId), isNotEmpty);
    });

    test('keeps a placeholder the diver switched onto', () async {
      await seedDive('hand', tanks: [placeholder(), oxygen()]);
      await db
          .into(db.gasSwitches)
          .insert(
            GasSwitchesCompanion.insert(
              id: 'gs1',
              diveId: 'hand',
              timestamp: 1200,
              tankId: 'placeholder',
              createdAt: 1,
            ),
          );

      final removed = await removeUnclaimedStarterCylinders('hand', const [
        GasMix(o2: 50),
      ]);

      expect(removed, 0);
      expect(await storedGases('hand'), [21, 100]);
    });

    test('keeps it when the computer recorded air', () async {
      await seedDive('hand', tanks: [placeholder()]);

      final removed = await removeUnclaimedStarterCylinders('hand', const [
        GasMix(),
      ]);

      expect(removed, 0);
      expect(await storedGases('hand'), [21]);
    });

    test('keeps it when the computer recorded no gas at all', () async {
      await seedDive('hand', tanks: [placeholder()]);

      expect(await removeUnclaimedStarterCylinders('hand', const []), 0);
      expect(await storedGases('hand'), [21]);
    });

    test('removes nothing from a dive that is gone', () async {
      expect(
        await removeUnclaimedStarterCylinders('missing', const [
          GasMix(o2: 50),
        ]),
        0,
      );
    });

    test('keeps a cylinder the diver edited', () async {
      await seedDive(
        'hand',
        tanks: [placeholder().copyWith(startPressure: 210)],
      );

      expect(
        await removeUnclaimedStarterCylinders('hand', const [GasMix(o2: 50)]),
        0,
      );
    });
  });

  group('consolidation of a computer reading', () {
    late DiveConsolidationService service;

    setUp(() => service = DiveConsolidationService(dives));

    // The Perdix reading of a CCR dive: bailout, diluent, and its oxygen
    // logged as 99%.
    Future<void> seedPerdix() => seedDive(
      'perdix',
      computerId: 'perdix-computer',
      tanks: const [
        DiveTank(
          id: 'ean50',
          gasMix: GasMix(o2: 50),
          role: TankRole.bailout,
          sourceTankIndex: 0,
        ),
        DiveTank(
          id: 'diluent',
          gasMix: GasMix(o2: 18, he: 49),
          role: TankRole.diluent,
          order: 1,
          sourceTankIndex: 1,
        ),
        DiveTank(
          id: 'o2-99',
          gasMix: GasMix(o2: 99),
          role: TankRole.oxygenSupply,
          order: 2,
          sourceTankIndex: 2,
        ),
      ],
    );

    test('drops the placeholder and pairs 99% with the diver\'s 100% '
        'oxygen', () async {
      await seedDive('hand', tanks: [placeholder(), oxygen()]);
      await seedPerdix();

      await service.apply(targetDiveId: 'hand', secondaryDiveIds: ['perdix']);

      expect(await storedGases('hand'), [100, 50, 18]);
    });

    test('no cylinder is offered to leave out where only a placeholder '
        'would stay, as apply adds them all (issue #6410)', () async {
      await seedDive('hand', tanks: [placeholder()]);
      await seedPerdix();
      final plan = const DiveConsolidationBuilder().build(
        await dives.getDivesByIds(['hand', 'perdix']),
        primaryDiveId: 'hand',
      );

      expect(await service.unmatchedCylinders(plan), isEmpty);
    });

    test('undo puts the placeholder back with no tombstone left', () async {
      await seedDive('hand', tanks: [placeholder(), oxygen()]);
      await seedPerdix();

      final outcome = await service.apply(
        targetDiveId: 'hand',
        secondaryDiveIds: ['perdix'],
      );
      await service.undo(outcome.snapshot);

      expect(await storedGases('hand'), [21, 100]);
      final tombstones = await (db.select(
        db.deletionLog,
      )..where((t) => t.recordId.equals('placeholder'))).get();
      expect(tombstones, isEmpty);
    });

    test('folding two hand-logged dives removes nothing', () async {
      await seedDive('hand', tanks: [placeholder()]);
      await seedDive(
        'other',
        computerId: 'other-computer',
        tanks: const [DiveTank(id: 'ean32', gasMix: GasMix(o2: 32))],
      );

      await service.apply(targetDiveId: 'hand', secondaryDiveIds: ['other']);

      expect(await storedGases('hand'), [21, 32]);
    });

    test('drops a placeholder the hand-logged dive brings into the '
        'reading', () async {
      await seedDive('hand', tanks: [placeholder(), oxygen()]);
      await seedPerdix();

      await service.apply(targetDiveId: 'perdix', secondaryDiveIds: ['hand']);

      expect(await storedGases('perdix'), [50, 18, 99]);
    });

    test('an event on the dropped placeholder comes across with no '
        'cylinder', () async {
      await seedDive('hand', tanks: [placeholder(), oxygen()]);
      await seedPerdix();
      await db
          .into(db.diveProfileEvents)
          .insert(
            DiveProfileEventsCompanion.insert(
              id: 'e1',
              diveId: 'hand',
              timestamp: 600,
              eventType: 'bookmark',
              tankId: const Value('placeholder'),
              createdAt: 1,
            ),
          );

      await service.apply(targetDiveId: 'perdix', secondaryDiveIds: ['hand']);

      final events = await (db.select(
        db.diveProfileEvents,
      )..where((e) => e.diveId.equals('perdix'))).get();
      expect(events.single.tankId, isNull);
    });

    test('the removed placeholder leaves the transmitter pairing '
        'certain', () async {
      await seedDive(
        'hand',
        tanks: [
          const DiveTank(
            id: 'twelve',
            volume: 12,
            startPressure: 210,
            endPressure: 70,
          ),
          placeholder(order: 1),
        ],
      );
      await seedDive(
        'perdix',
        computerId: 'perdix-computer',
        tanks: const [
          DiveTank(
            id: 'air',
            gasMix: GasMix(),
            sourceTankIndex: 0,
            transmitterSerial: 'TX-1',
          ),
        ],
      );

      await service.apply(targetDiveId: 'hand', secondaryDiveIds: ['perdix']);

      final rows = await (db.select(
        db.diveTanks,
      )..where((t) => t.diveId.equals('hand'))).get();
      expect(rows.map((r) => r.id), ['twelve']);
      expect(rows.single.transmitterSerial, 'TX-1');
    });

    test('a fold judges the cylinders as they stand, not as planned', () async {
      await seedDive('hand', tanks: [placeholder()]);
      await seedPerdix();
      final plan = DiveConsolidationPlan(
        primary: (await dives.getDiveById('hand'))!,
        secondaries: [(await dives.getDiveById('perdix'))!],
        offsetsSeconds: const {'hand': 0, 'perdix': 0},
        tankMerges: const {},
        previewSeries: const {},
      );
      // The diver names the cylinder after the plan was built.
      await (db.update(db.diveTanks)..where((t) => t.id.equals('placeholder')))
          .write(const DiveTanksCompanion(tankName: Value('Left')));

      expect(await unclaimedStarterIdsOfFold(plan), isEmpty);
    });

    test('a fold reads the cylinders without decoding profiles', () async {
      await seedDive('hand', tanks: [placeholder()]);
      await seedPerdix();
      final plan = DiveConsolidationPlan(
        primary: (await dives.getDiveById('hand'))!,
        secondaries: [(await dives.getDiveById('perdix'))!],
        offsetsSeconds: const {'hand': 0, 'perdix': 0},
        tankMerges: const {},
        previewSeries: const {},
      );

      expect(await unclaimedStarterIdsOfFold(plan, dives: _NoSampleDecode()), {
        'placeholder',
      });
    });

    test('a fold removes only cylinders its undo snapshot holds', () async {
      await seedDive('hand', tanks: [placeholder()]);
      await seedPerdix();
      final plan = DiveConsolidationPlan(
        primary: (await dives.getDiveById('hand'))!,
        secondaries: [(await dives.getDiveById('perdix'))!],
        offsetsSeconds: const {'hand': 0, 'perdix': 0},
        tankMerges: const {},
        previewSeries: const {},
      );

      // A placeholder saved after the snapshot was taken has no row for
      // undo to put back, so it stays.
      expect(await unclaimedStarterIdsOfFold(plan, among: const {}), isEmpty);
      expect(
        await unclaimedStarterIdsOfFold(plan, among: const {'placeholder'}),
        {'placeholder'},
      );
    });

    test('keeps the placeholder a computer cylinder merged into', () async {
      await seedDive('hand', tanks: [placeholder()]);
      await seedDive(
        'perdix',
        computerId: 'perdix-computer',
        tanks: const [
          DiveTank(id: 'air', gasMix: GasMix(), sourceTankIndex: 0),
        ],
      );

      await service.apply(targetDiveId: 'hand', secondaryDiveIds: ['perdix']);

      expect(await storedGases('hand'), [21]);
    });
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
