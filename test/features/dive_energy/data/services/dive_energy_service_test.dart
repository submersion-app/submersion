import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_energy/data/services/dive_energy_exporter.dart';
import 'package:submersion/features/dive_energy/data/services/dive_energy_service.dart';
import 'package:submersion/features/dive_energy/domain/services/dive_energy_estimator.dart';
import 'package:submersion/features/dive_import/data/services/dive_export_facts.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    as sites;
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/data/repositories/diver_weight_entry_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';
import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DiveEnergyRepository energy;
  late DiverWeightEntryRepository weights;

  setUp(() async {
    db = await setUpTestDatabase();
    energy = DiveEnergyRepository(db);
    weights = DiverWeightEntryRepository(db);
    final now = DateTime(2026, 1, 1, 9);
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: const Value('diver-1'),
            name: const Value('Test diver'),
            createdAt: Value(now.millisecondsSinceEpoch),
            updatedAt: Value(now.millisecondsSinceEpoch),
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(now.millisecondsSinceEpoch),
            createdAt: Value(now.millisecondsSinceEpoch),
            updatedAt: Value(now.millisecondsSinceEpoch),
          ),
        );
    await weights.createEntry(
      DiverWeightEntry(
        id: '',
        diverId: 'diver-1',
        measuredAt: now,
        weightKg: 70,
        createdAt: now,
        updatedAt: now,
      ),
    );
  });

  tearDown(tearDownTestDatabase);

  Dive dive({String id = 'dive-1', String? diverId = 'diver-1'}) => Dive(
    id: id,
    diverId: diverId,
    dateTime: DateTime(2026, 1, 1, 9),
    entryTime: DateTime(2026, 1, 1, 9),
    exitTime: DateTime(2026, 1, 1, 10),
  );

  for (final east in [true, false]) {
    test(
      'estimate and revision use the actual ${east ? "site" : "entry"} instant',
      () async {
        const capeTown = sites.GeoPoint(-33.92, 18.42);
        const newYork = sites.GeoPoint(40.71, -74.01);
        const site = sites.DiveSite(
          id: 'site',
          name: 'Site',
          location: capeTown,
        );
        final entry = east ? null : newYork;
        final clock = DateTime.utc(2026, 2, 1, 9);
        final instant = DateTime.utc(2026, 2, 1, east ? 7 : 14);
        final plan = Dive(
          id: 'dive-1',
          diverId: 'diver-1',
          dateTime: clock.subtract(const Duration(hours: 2)),
          entryTime: clock,
          runtime: const Duration(hours: 1),
          site: site,
          entryLocation: entry,
        );
        await db
            .into(db.diveSites)
            .insert(
              DiveSitesCompanion.insert(
                id: site.id,
                name: site.name,
                latitude: Value(capeTown.latitude),
                longitude: Value(capeTown.longitude),
                createdAt: 1,
                updatedAt: 1,
              ),
            );
        await db
            .update(db.dives)
            .write(
              DivesCompanion(
                diverId: Value(plan.diverId),
                siteId: Value(site.id),
                entryLatitude: Value(entry?.latitude),
                entryLongitude: Value(entry?.longitude),
                diveDateTime: Value(plan.dateTime.millisecondsSinceEpoch),
                entryTime: Value(clock.millisecondsSinceEpoch),
              ),
            );
        Future<DiverWeightEntry> add(DateTime at, double kg) =>
            weights.createEntry(
              DiverWeightEntry(
                id: '',
                diverId: 'diver-1',
                measuredAt: at,
                weightKg: kg,
                createdAt: at,
                updatedAt: at,
              ),
            );
        final current = await add(instant, 76);
        final before = await readDiveExportFacts(db, plan.id);
        expect(before!.energyRevision, startsWith('weight:${current.id}:'));
        await add(instant.add(const Duration(hours: 1)), 99);
        final result = await DiveEnergyService(
          energy: energy,
          weights: weights,
        ).recalculate(plan);
        expect(result!.inputs['bodyWeightKg'], 76);
        expect(
          (await readDiveExportFacts(db, plan.id))!.energyRevision,
          before.energyRevision,
        );
      },
    );
  }

  test('recalculate writes an estimate using the historical weight', () async {
    final result = await DiveEnergyService(
      energy: energy,
      weights: weights,
    ).recalculate(dive());

    expect(result, isNotNull);
    expect(result!.provenance.name, 'estimated');
    expect(result.activeKilocalories, closeTo(330.75, 0.0001));
    expect(result.inputs['weightMeasuredAt'], isNotNull);
  });

  test(
    'recalculateAll skips dives without a diver or measured runtime',
    () async {
      final service = DiveEnergyService(energy: energy, weights: weights);

      expect(
        await service.recalculateAll([
          dive(),
          dive(id: 'missing-diver', diverId: null),
          Dive(
            id: 'no-runtime',
            diverId: 'diver-1',
            dateTime: DateTime(2026, 1, 1, 9),
          ),
        ]),
        1,
      );
    },
  );

  test('recalculate skips when no historical weight can estimate it', () async {
    final service = DiveEnergyService(energy: energy, weights: weights);

    expect(
      await service.recalculate(
        Dive(
          id: 'no-weight',
          diverId: 'unknown-diver',
          dateTime: DateTime(2026, 1, 1, 9),
          entryTime: DateTime(2026, 1, 1, 9),
          exitTime: DateTime(2026, 1, 10),
        ),
      ),
      isNull,
    );
  });

  test('an estimate goes with the weight or the length it came from', () async {
    final service = DiveEnergyService(energy: energy, weights: weights);
    await service.recalculate(dive());
    expect(await energy.candidatesForDive('dive-1'), hasLength(1));

    await service.recalculate(
      Dive(id: 'dive-1', diverId: 'diver-1', dateTime: DateTime(2026, 1, 1, 9)),
    );
    expect(await energy.candidatesForDive('dive-1'), isEmpty);

    await service.recalculate(dive());
    await db.delete(db.diverWeightEntries).go();
    final revision = (await readDiveExportFacts(db, 'dive-1'))!.energyRevision;
    expect(revision, startsWith('estimate:'));
    expect(await DiveEnergyExporter(energy).resolve(dive(), revision), isNull);
    expect(await energy.candidatesForDive('dive-1'), isEmpty);
  });

  test('an export leaves out energy of a recording that is gone', () async {
    await (db.update(db.dives)..where((t) => t.id.equals('dive-1'))).write(
      DivesCompanion(
        diverId: const Value('diver-1'),
        // A wall clock as UTC, as dives are stored, after the weight's day.
        diveDateTime: Value(DateTime.utc(2026, 1, 2, 9).millisecondsSinceEpoch),
      ),
    );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-1',
            diveId: 'dive-1',
            importedAt: DateTime.utc(2026),
            createdAt: DateTime.utc(2026),
          ),
        );
    await energy.upsertImported(
      diveId: 'dive-1',
      activeKilocalories: 150,
      sourceId: 'workout-1',
      sourceName: 'Apple Watch',
    );

    final revision = (await readDiveExportFacts(db, 'dive-1'))!.energyRevision;
    expect(revision, startsWith('weight:'));
    expect(
      await DiveEnergyExporter(energy).resolve(dive(), revision),
      closeTo(330.75, 0.0001),
    );
  });

  test('clearing an estimate keeps the diver\'s own value', () async {
    final service = DiveEnergyService(energy: energy, weights: weights);
    await service.recalculate(dive());
    await energy.setManualOverride(diveId: 'dive-1', activeKilocalories: 400);

    await energy.clearEstimate('dive-1');

    expect(
      (await energy.candidatesForDive('dive-1')).single.provenance.name,
      'manual',
    );
  });

  test('calories cover the length of the workout', () async {
    final result = await DiveEnergyService(energy: energy, weights: weights)
        .recalculate(
          Dive(
            id: 'dive-1',
            diverId: 'diver-1',
            dateTime: DateTime.utc(2026, 1, 2, 9),
            entryTime: DateTime.utc(2026, 1, 2, 9),
            // Mistyped: the profile says 40 minutes.
            exitTime: DateTime.utc(2026, 1, 2, 10, 40),
            profile: const [
              DiveProfilePoint(timestamp: 0, depth: 0),
              DiveProfilePoint(timestamp: 1200, depth: 18),
              DiveProfilePoint(timestamp: 2400, depth: 0),
            ],
          ),
        );

    expect(result!.activeKilocalories, closeTo(220.5, 0.001));
  });

  test('custom estimators receive the default MET parameter', () async {
    final estimator = _FixedEstimator();
    await DiveEnergyService(
      energy: energy,
      weights: weights,
      estimator: estimator,
    ).recalculate(dive());

    expect(estimator.seenMet, MetEnergyEstimator.defaultMet);
  });

  test('uses the database weight repository by default', () async {
    final result = await DiveEnergyService(energy: energy).recalculate(dive());

    expect(result, isNotNull);
    expect(result!.activeKilocalories, closeTo(330.75, 0.0001));
  });
}

class _FixedEstimator implements DiveEnergyEstimator {
  double? seenMet;

  @override
  String get method => 'fixed';

  @override
  String get algorithmVersion => 'fixed-v1';

  @override
  EnergyEstimationResult estimate(EnergyEstimationInput input) {
    seenMet = input.met;
    return const EnergyEstimationResult.success(
      activeKilocalories: 1,
      inputs: {},
      parameters: {},
    );
  }
}
